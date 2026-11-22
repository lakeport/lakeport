import LakeportSession.Supervisor.DriverValidationCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety Reservation

theorem begin_validated_domain (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant)
    (old : ValidatedDomain s) : ValidatedDomain (beginCall s purpose bytes grant).state :=
  domain_inherited_preserves s _ (Or.inl (domain_begin s purpose bytes grant))
    (validation_inherited_begin s purpose bytes grant) old

theorem offer_validated_domain (s : Supervisor.State) (candidate : Candidate) (old : ValidatedDomain s) :
    ValidatedDomain (offerCore s candidate).state := by
  unfold offerCore
  repeat' first
    | exact old
    | (solve | intro reload present active; simp [ValidatedPhase,ok] at active)
    | split
    | dsimp only

theorem cut_validated_domain (s : Supervisor.State) (old : ValidatedDomain s) :
    ValidatedDomain (cutCore s).state := by
  unfold cutCore
  repeat' first
    | exact old
    | (solve | intro reload present active; simp [ValidatedPhase,ok] at active)
    | split
    | dsimp only

theorem candidate_fault_validated_domain (s : Supervisor.State) (target : Nat) :
    ValidatedDomain (candidateFault s target).state := by
  intro reload present active
  simp only [candidateFault] at present
  cases present

theorem checkpoint_validated_domain (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint)
    (old : ValidatedDomain s) : ValidatedDomain (checkpointCore s token checkpoint).state := by
  unfold checkpointCore
  repeat' first
    | exact old
    | exact candidate_fault_validated_domain s _
    | (solve | intro reload present active; simp [ValidatedPhase,ok] at active)
    | split
    | dsimp only

theorem accepted_validated_domain (s : Supervisor.State) (reply : Accepted)
    (health : LocalPausedInv s) (old : ValidatedDomain s) : ValidatedDomain (acceptCore s reply).state := by
  unfold acceptCore
  split
  · exact candidate_fault_validated_domain s _
  · exact domain_inherited_preserves s _ (domain_accepted_cases s reply health)
      (validation_inherited_accepted s reply) old

theorem ack_validated_domain (s : Supervisor.State) (pub : Publication) (old : ValidatedDomain s) :
    ValidatedDomain (ackCore s pub).state := by
  unfold ackCore
  split
  · exact old
  · exact begin_validated_domain s _ _ _ old

theorem presentation_failure_validated_domain (s : Supervisor.State) (pub : Publication)
    (health : LocalPausedInv s) (old : ValidatedDomain s) :
    ValidatedDomain (presentationFailedCore s pub).state := by
  unfold presentationFailedCore
  split
  · exact old
  · split
    · exact fault_validated_domain s health old
    · exact begin_validated_domain s _ _ _ old

theorem delivery_validation_inherited (s : Supervisor.State) (id : OriginId) :
    ValidationInherited s (deliveryCore s id).state := by
  unfold deliveryCore
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_begin s _ _ _)
    | split
    | dsimp only
  rename_i owner payload ownedFound completed absent good
  have started := validation_inherited_begin s .delivery payload.body owner.grant
  let next : Supervisor.State := {(beginCall s .delivery payload.body owner.grant).state with
    flight := (beginCall s .delivery payload.body owner.grant).state.flight.map (fun f => {f with delivery := some id})}
  have modified : ValidationInherited (beginCall s .delivery payload.body owner.grant).state next :=
    validation_inherited_frame _ _ rfl rfl
  exact validation_inherited_trans s _ _ (validation_inherited_trans s _ _ started modified)
    (validation_inherited_invalidate next)

theorem delivery_validated_domain (s : Supervisor.State) (id : OriginId) (old : ValidatedDomain s) :
    ValidatedDomain (deliveryCore s id).state :=
  domain_inherited_preserves s _ (disposition_delivery_core s id) (delivery_validation_inherited s id) old

theorem copy_request_validated_domain (s : Supervisor.State) (id : OriginId) (old : ValidatedDomain s) :
    ValidatedDomain (requestCopy s id).state :=
  domain_inherited_preserves s _ (domain_copy s id) (validation_inherited_copy s id) old

theorem copied_validated_domain (s : Supervisor.State) (copy : Copy) (old : ValidatedDomain s) :
    ValidatedDomain (copied s copy).state :=
  domain_inherited_preserves s _ (domain_copied s copy) (validation_inherited_copied s copy) old

theorem presented_validated_domain (s : Supervisor.State) (token : Token) (commit : PresentationCommitId)
    (count : Nat) (empty : Bool) (health : LocalPausedInv s) (old : ValidatedDomain s) :
    ValidatedDomain (presentedReply s token commit count empty).state :=
  domain_inherited_preserves s _ (domain_presented s token commit count empty health)
    (validation_inherited_presented s token commit count empty) old

end LakeportSession.Supervisor.Driver
