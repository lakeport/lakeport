import LakeportSession.Supervisor.DriverDrainKeepRetained
import LakeportSession.Supervisor.DriverManagedPendingOrigins
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

/-- Reverse correspondence for the observer retry class only. Other call purposes
and retained Copy authority have separate completeness obligations. -/
def PendingDrainIntent (s : State) : Prop :=
  ∀ flight, s.core.flight = some flight → flight.token.purpose = .drainObserver →
    ∃ retry, s.retries.drain = some retry ∧ retry.attempt = flight.token ∧ retry.status = .flying

theorem event_pending_drain_intent (s : State) (event : Event) (old : PendingDrainIntent s)
    (slots : SlotFlight s) (health : LocalPausedInv s.core)
    (foreign : ForeignPurpose s.core) (live : PendingTargetsLive s.core) :
    PendingDrainIntent (eventStep s event).state := by
  intro flight pending purpose
  have afterForeign := event_foreign s event foreign
  have afterLive := event_pending_targets_live s event live
  have managed : ManagedPurpose flight.token.purpose := Or.inl purpose
  rcases event_pending_managed_origin s event flight pending managed with inherited | issued | other
  · obtain ⟨previous,before,same⟩ := inherited
    have oldPurpose : previous.token.purpose = .drainObserver := by rw [←same]; exact purpose
    obtain ⟨retry,record,attempt,flying⟩ := old previous before oldPurpose
    have kept := inherited_flying_drain_record s event previous flight retry before pending same purpose record flying slots health foreign afterForeign afterLive
    exact ⟨retry,kept,attempt.trans same.symm,flying⟩
  · exact issued.2
  · rw [purpose] at other
    cases other.1

structure DrainIntentContext (s : State) : Prop where
  support : SlotContext s
  liveSlots : SlotLive s
  pendingLive : PendingTargetsLive s.core
  intent : PendingDrainIntent s

theorem event_drain_intent_context (s : State) (event : Event) (old : DrainIntentContext s) :
    DrainIntentContext (eventStep s event).state :=
  ⟨event_slot_context s event old.support,event_slots_live s event old.liveSlots,
    event_pending_targets_live s event old.pendingLive,
    event_pending_drain_intent s event old.intent old.support.slots old.support.paused old.support.foreign old.pendingLive⟩

theorem trace_drain_intent_context (s : State) (events : List Event) (old : DrainIntentContext s) :
    DrainIntentContext (trace s events) := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_drain_intent_context s event old)

/-- Current pending observer calls have a currently retained flying retry
with the exact full token, across arbitrary checked external/internal events. -/
theorem boot_trace_pending_drain_intent (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    PendingDrainIntent (trace initial events) := by
  have support : SlotContext initial :=
    ⟨boot_trace_slot_flight binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_trace_exclusive binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_trace_foreign binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_profile_healthy binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial booted,
      boot_trace_cut_identity binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_trace_local_paused binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted⟩
  have seedIntent : PendingDrainIntent initial := by
    unfold boot at booted
    split at booted
    · simp only [Except.ok.injEq] at booted
      subst initial
      intro flight pending purpose
      cases pending
    · simp at booted
  have context : DrainIntentContext initial :=
    ⟨support,
      boot_trace_slots_live binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_trace_pending_targets_live binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      seedIntent⟩
  exact (trace_drain_intent_context initial events context).intent
end LakeportSession.Supervisor.Driver
