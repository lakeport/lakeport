import LakeportSession.Supervisor.DriverRetainedAckCore
import LakeportSession.Supervisor.DriverAckCallSources
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Calls

def AckPendingResult (before : Supervisor.State) (result : Supervisor.Result) : Prop :=
  ∀ flight, result.state.flight = some flight → flight.token.purpose = .presentationAck →
    (∃ previous, before.flight = some previous ∧ flight.token = previous.token) ∨
      .call flight.token ∈ result.directives

theorem ordinary_call_member (directives : List Directive) (token : Token) :
    .call token ∈ ordinaryDirectives directives ↔ .call token ∈ directives := by
  induction directives with
  | nil => rfl
  | cons head rest ih => cases head <;> simp_all [ordinaryDirectives]

theorem ack_core_pending_result (s : Supervisor.State) (pub : Publication) : AckPendingResult s (ackCore s pub) := by
  simp only [ackCore,beginCall,bne_self_eq_false,reduceCtorEq,Bool.false_or,Bool.or_false,Bool.false_eq_true,ite_false]
  repeat' first
    | (solve | intro flight pending purpose; exact Or.inl ⟨flight,pending,rfl⟩)
    | split
    | dsimp only
  all_goals
    intro flight pending purpose
    have same := Option.some.inj pending
    subst flight
    exact Or.inr List.mem_cons_self

theorem finish_ack_pending_result (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (proposed : AckPendingResult s result) : AckPendingResult s (finishCore s result nonce) := by
  intro flight pending purpose
  unfold finishCore at pending ⊢
  dsimp only at pending ⊢
  split at pending
  · exact Or.inl ⟨flight,pending,rfl⟩
  · rename_i ordinary
    simp only [ite_eq_right ordinary]
    have admittedPending : (admitProposal s result).state.flight = some flight := pending
    have normal : admitProposal s result = withRetirements s result := by
      unfold admitProposal at admittedPending ⊢
      dsimp only at admittedPending ⊢
      split
      · rfl
      · rename_i denied
        rw [ite_eq_right denied] at admittedPending
        change (fault s).state.flight = some flight at admittedPending
        have empty : (fault s).state.flight = none := by
          unfold fault
          repeat' first | rfl | split | dsimp only
        rw [empty] at admittedPending
        cases admittedPending
    have rawPending : result.state.flight = some flight := by rw [normal] at pending; exact pending
    rcases proposed flight rawPending purpose with inherited | called
    · exact Or.inl inherited
    · apply Or.inr
      rw [normal]
      apply List.mem_append_left
      apply (ordinary_call_member _ flight.token).mpr
      exact List.mem_append_left _ called

theorem publish_ack_pending_result (s : State) (pub : Publication) (flight : Flight)
    (pending : (publish s (ackCore s.core pub)).state.core.flight = some flight)
    (purpose : flight.token.purpose = .presentationAck) :
    (∃ previous, s.core.flight = some previous ∧ flight.token = previous.token) ∨
      .call flight.token ∈ (publish s (ackCore s.core pub)).directives := by
  rw [publish_core] at pending
  exact finish_ack_pending_result s.core (ackCore s.core pub) 0 (ack_core_pending_result s.core pub) flight pending purpose
end LakeportSession.Supervisor.Driver
