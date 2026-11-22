import LakeportSession.Supervisor.DriverReservationCore
import LakeportSession.Supervisor.DispositionDomain
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety Reservation

theorem disposition_offer_core (s : Supervisor.State) (candidate : Candidate) : DomainCases s (offerCore s candidate) := by
  simp only [offerCore]
  repeat' first | (solve | exact Or.inl ⟨rfl,rfl,rfl,rfl⟩) | split | dsimp only

theorem disposition_cut_core (s : Supervisor.State) : DomainCases s (cutCore s) := by
  simp only [cutCore]
  repeat' first | (solve | exact Or.inl ⟨rfl,rfl,rfl,rfl⟩) | split | dsimp only

theorem disposition_checkpoint_core (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) :
    DomainCases s (checkpointCore s token checkpoint) := by
  simp only [checkpointCore]
  repeat' first
    | (solve | exact Or.inl ⟨rfl,rfl,rfl,rfl⟩)
    | (solve | apply Or.inr; simp [ValidatedPhase,candidateFault])
    | split
    | dsimp only

theorem disposition_accept_core (s : Supervisor.State) (reply : Accepted) (health : LocalPausedInv s) :
    DomainCases s (acceptCore s reply) := by
  unfold acceptCore
  split
  · apply Or.inr; simp [ValidatedPhase,candidateFault]
  · exact domain_accepted_cases s reply health

theorem disposition_ack_core (s : Supervisor.State) (pub : Publication) : DomainCases s (ackCore s pub) := by
  unfold ackCore
  split
  · exact Or.inl (disposition_frame_refl s)
  · exact Or.inl (domain_begin s _ _ _)

theorem disposition_presentation_failure_core (s : Supervisor.State) (pub : Publication) (health : LocalPausedInv s) :
    DomainCases s (presentationFailedCore s pub) := by
  unfold presentationFailedCore
  split
  · exact Or.inl (disposition_frame_refl s)
  · split
    · exact domain_fault_cases s health
    · exact Or.inl (domain_begin s _ _ _)

theorem disposition_delivery_core (s : Supervisor.State) (id : OriginId) : DomainCases s (deliveryCore s id) := by
  unfold deliveryCore
  repeat' first
    | (solve | exact Or.inl (disposition_frame_refl s))
    | (solve | exact Or.inl (domain_begin s _ _ _))
    | split
    | dsimp only
  rename_i owner payload ownedFound completed absent good
  have frame := domain_begin s .delivery payload.body owner.grant
  have invalidated := domain_invalidate {(beginCall s .delivery payload.body owner.grant).state with
    flight := (beginCall s .delivery payload.body owner.grant).state.flight.map (fun f => {f with delivery := some id})}
  exact Or.inl ⟨invalidated.owned.trans frame.owned,invalidated.table.trans frame.table,
    invalidated.withdrawn.trans frame.withdrawn,invalidated.deliveries.trans frame.deliveries⟩

theorem finish_domain_cases (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (health : LocalPausedInv s) (proposed : DomainCases s result) (journal : Journal s result) :
    DomainCases s (finishCore s result nonce) := by
  unfold finishCore
  dsimp only
  split
  · exact Or.inl (disposition_frame_refl s)
  · have consistent := admitted_journal s result journal
    unfold Journal at consistent
    rw [←consistent]
    exact admitted_domain_cases s result health proposed

theorem publish_domain_cases (s : State) (result : Supervisor.Result) (nonce : Nat)
    (health : LocalPausedInv s.core) (proposed : DomainCases s.core result) (journal : Journal s.core result) :
    DispositionFrame s.core (publish s result nonce).state.core ∨
      ¬ValidatedPhase (publish s result nonce).state.core := by
  rw [publish_core]
  exact finish_domain_cases s.core result nonce health proposed journal
end LakeportSession.Supervisor.Driver
