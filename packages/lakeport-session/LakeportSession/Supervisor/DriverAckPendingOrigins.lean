import LakeportSession.Supervisor.DriverAckPendingMint
import LakeportSession.Supervisor.DriverPendingTokenFrame
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def AckPendingSeen (initial : State) (events : List Event) (token : Token) (awaited : Option Publication) : Prop :=
  ∃ prior event later, events = prior ++ event :: later ∧ AckCallEvent event ∧
    .call token ∈ (eventStep (trace initial prior) event).directives ∧
    awaited = (eventStep (trace initial prior) event).state.core.awaiting

theorem trace_pending_ack_origin (initial : State) (events : List Event) (flight : Flight)
    (pending : (trace initial events).core.flight = some flight)
    (purpose : flight.token.purpose = .presentationAck) :
    (∃ previous, initial.core.flight = some previous ∧ flight.token = previous.token ∧
      (trace initial events).core.awaiting = initial.core.awaiting) ∨
    AckPendingSeen initial events flight.token (trace initial events).core.awaiting := by
  induction events generalizing initial with
  | nil => exact Or.inl ⟨flight,pending,rfl,rfl⟩
  | cons event rest ih =>
    rcases ih (eventStep initial event).state pending with inherited | seen
    · obtain ⟨middle,stored,same,frame⟩ := inherited
      have midPurpose : middle.token.purpose = .presentationAck := by rw [←same]; exact purpose
      rcases event_ack_pending_mint initial event middle stored midPurpose with previous | called
      · obtain ⟨old,before,retained⟩ := previous
        exact Or.inl ⟨old,before,same.trans retained,
          frame.trans (pending_await_continuity initial event middle stored)⟩
      · obtain ⟨site,emitted⟩ := called
        exact Or.inr ⟨[],event,rest,rfl,site,by change .call flight.token ∈ (eventStep initial event).directives; rw [same]; exact emitted,frame⟩
    · obtain ⟨prior,mint,later,decomposition,site,emitted,frame⟩ := seen
      apply Or.inr
      refine ⟨event :: prior,mint,later,?_,site,emitted,frame⟩
      rw [decomposition]
      rfl

theorem boot_pending_ack_origin (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (flight : Flight) (pending : (trace initial events).core.flight = some flight)
    (purpose : flight.token.purpose = .presentationAck) :
    AckPendingSeen initial events flight.token (trace initial events).core.awaiting := by
  have empty : initial.core.flight = none := by
    unfold boot at booted
    split at booted
    · simp only [Except.ok.injEq] at booted
      subst initial
      rfl
    · simp at booted
  rcases trace_pending_ack_origin initial events flight pending purpose with inherited | seen
  · obtain ⟨previous,stored,token,frame⟩ := inherited
    rw [empty] at stored
    cases stored
  · exact seen
end LakeportSession.Supervisor.Driver
