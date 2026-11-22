import LakeportSession.Supervisor.DriverState
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Current flying-attempt correlation, distinct from historical causal source,
counts and eligibility. Waiting/ready/exhausted slots authorize no issued work. -/
structure SlotFlight (s : State) : Prop where
  ack : ∀ retry, s.retries.ack = some retry → retry.status = .flying →
    ∃ flight, s.core.flight = some flight ∧ flight.token = retry.attempt ∧
      flight.token.purpose = .presentationAck
  drain : ∀ retry, s.retries.drain = some retry → retry.status = .flying →
    ∃ flight, s.core.flight = some flight ∧ flight.token = retry.attempt ∧
      flight.token.purpose = .drainObserver
  delivery : ∀ retry, s.retries.delivery = some retry → retry.status = .flying →
    ∃ flight, s.core.flight = some flight ∧ flight.token = retry.attempt ∧
      flight.token.purpose = .delivery ∧ flight.delivery = some retry.origin
  copy : ∀ retry, s.retries.copy = some retry → retry.status = .flying →
    ∃ copied, s.core.copying = some copied ∧ copied.token = retry.attempt ∧
      copied.origin = retry.origin

theorem empty_slot_flight (s : State) (empty : s.retries = {}) : SlotFlight s := by
  constructor <;> intro retry stored flying <;> rw [empty] at stored <;> cases stored

theorem slot_flight_frame (s next : State) (old : SlotFlight s)
    (slots : next.retries = s.retries) (pending : next.core.flight = s.core.flight)
    (copying : next.core.copying = s.core.copying) : SlotFlight next := by
  constructor
  · intro retry stored flying
    rw [slots] at stored
    obtain ⟨flight,held,token,purpose⟩ := old.ack retry stored flying
    exact ⟨flight,pending.trans held,token,purpose⟩
  · intro retry stored flying
    rw [slots] at stored
    obtain ⟨flight,held,token,purpose⟩ := old.drain retry stored flying
    exact ⟨flight,pending.trans held,token,purpose⟩
  · intro retry stored flying
    rw [slots] at stored
    obtain ⟨flight,held,token,purpose,origin⟩ := old.delivery retry stored flying
    exact ⟨flight,pending.trans held,token,purpose,origin⟩
  · intro retry stored flying
    rw [slots] at stored
    obtain ⟨copied,held,token,origin⟩ := old.copy retry stored flying
    exact ⟨copied,copying.trans held,token,origin⟩

theorem boot_slot_flight (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    SlotFlight initial := by
  unfold boot at booted
  split at booted
  · simp only [Except.ok.injEq] at booted
    subst initial
    exact empty_slot_flight _ rfl
  · simp at booted
end LakeportSession.Supervisor.Driver
