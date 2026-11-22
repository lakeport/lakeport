import LakeportSession.Supervisor.DriverPendingOriginEvents
import LakeportSession.Supervisor.DriverManagedCallSites
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- A newly minted managed-domain flight is backed by the actual corresponding
flying intent. Inherited-token preservation is a separate trace obligation. -/
theorem event_pending_managed_origin (s : State) (event : Event) (flight : Flight)
    (pending : (eventStep s event).state.core.flight = some flight)
    (managed : ManagedPurpose flight.token.purpose) :
    (∃ previous, s.core.flight = some previous ∧ flight.token = previous.token) ∨
    (flight.token.purpose = .drainObserver ∧ ∃ retry,
      (eventStep s event).state.retries.drain = some retry ∧ retry.attempt = flight.token ∧ retry.status = .flying) ∨
    (flight.token.purpose = .delivery ∧ ∃ retry,
      (eventStep s event).state.retries.delivery = some retry ∧ retry.attempt = flight.token ∧ retry.status = .flying) := by
  have notRebuild : flight.token.purpose ≠ .rebuild := by
    rcases managed with equal | equal <;> simp [equal]
  rcases event_pending_nonrebuild_origin s event flight pending notRebuild with inherited | emitted
  · exact Or.inl inherited
  · rcases event_managed_call_site s event flight.token emitted managed with ⟨site,purpose⟩ | ⟨origin,site,purpose⟩
    · rw [site] at emitted ⊢
      obtain ⟨retry,current,stored,currentPending,same,flying,currentToken⟩ := start_drain_call_link s flight.token emitted
      exact Or.inr (Or.inl ⟨purpose,retry,stored,same,flying⟩)
    · rw [site] at emitted ⊢
      obtain ⟨retry,current,stored,currentPending,originEqual,same,flying,currentToken⟩ := start_delivery_call_link s origin flight.token emitted
      exact Or.inr (Or.inr ⟨purpose,retry,stored,same,flying⟩)
end LakeportSession.Supervisor.Driver
