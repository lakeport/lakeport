import LakeportSession.Supervisor.DriverDeliveryKeepRetained
import LakeportSession.Supervisor.DriverManagedPendingOrigins
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

/-- Reverse correspondence for the delivery retry class only. Other call purposes
and retained Copy authority have separate completeness obligations. -/
def PendingDeliveryIntent (s : State) : Prop :=
  ∀ flight, s.core.flight = some flight → flight.token.purpose = .delivery →
    ∃ retry, s.retries.delivery = some retry ∧ retry.attempt = flight.token ∧ retry.status = .flying

theorem event_pending_delivery_intent (s : State) (event : Event) (old : PendingDeliveryIntent s)
    (slots : SlotFlight s) (liveSlots : SlotLive s) (health : LocalPausedInv s.core)
    (foreign : ForeignPurpose s.core) (live : PendingTargetsLive s.core) :
    PendingDeliveryIntent (eventStep s event).state := by
  intro flight pending purpose
  have afterForeign := event_foreign s event foreign
  have afterLive := event_pending_targets_live s event live
  have managed : ManagedPurpose flight.token.purpose := Or.inr purpose
  rcases event_pending_managed_origin s event flight pending managed with inherited | issued | other
  · obtain ⟨previous,before,same⟩ := inherited
    have oldPurpose : previous.token.purpose = .delivery := by rw [←same]; exact purpose
    obtain ⟨retry,record,attempt,flying⟩ := old previous before oldPurpose
    have kept := inherited_flying_delivery_record s event previous flight retry before pending same purpose record flying slots liveSlots health foreign afterForeign afterLive
    exact ⟨retry,kept,attempt.trans same.symm,flying⟩
  · rw [purpose] at issued
    cases issued.1
  · exact other.2

structure DeliveryIntentContext (s : State) : Prop where
  support : SlotContext s
  liveSlots : SlotLive s
  pendingLive : PendingTargetsLive s.core
  intent : PendingDeliveryIntent s

theorem event_delivery_intent_context (s : State) (event : Event) (old : DeliveryIntentContext s) :
    DeliveryIntentContext (eventStep s event).state :=
  ⟨event_slot_context s event old.support,event_slots_live s event old.liveSlots,
    event_pending_targets_live s event old.pendingLive,
    event_pending_delivery_intent s event old.intent old.support.slots old.liveSlots old.support.paused old.support.foreign old.pendingLive⟩

theorem trace_delivery_intent_context (s : State) (events : List Event) (old : DeliveryIntentContext s) :
    DeliveryIntentContext (trace s events) := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_delivery_intent_context s event old)

/-- Current pending delivery calls have a currently retained flying retry
with the exact full token, across arbitrary checked external/internal events. -/
theorem boot_trace_pending_delivery_intent (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    PendingDeliveryIntent (trace initial events) := by
  have support : SlotContext initial :=
    ⟨boot_trace_slot_flight binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_trace_exclusive binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_trace_foreign binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_profile_healthy binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial booted,
      boot_trace_cut_identity binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_trace_local_paused binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted⟩
  have seedIntent : PendingDeliveryIntent initial := by
    unfold boot at booted
    split at booted
    · simp only [Except.ok.injEq] at booted
      subst initial
      intro flight pending purpose
      cases pending
    · simp at booted
  have context : DeliveryIntentContext initial :=
    ⟨support,
      boot_trace_slots_live binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_trace_pending_targets_live binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      seedIntent⟩
  exact (trace_delivery_intent_context initial events context).intent
theorem delivery_intent_origin (s : State) (intent : PendingDeliveryIntent s) (slots : SlotFlight s)
    (flight : Flight) (pending : s.core.flight = some flight) (purpose : flight.token.purpose = .delivery) :
    ∃ retry, s.retries.delivery = some retry ∧ retry.attempt = flight.token ∧ retry.status = .flying ∧
      flight.delivery = some retry.origin := by
  obtain ⟨retry,record,attempt,flying⟩ := intent flight pending purpose
  obtain ⟨actual,held,same,kind,origin⟩ := slots.delivery retry record flying
  cases Option.some.inj (pending.symm.trans held)
  exact ⟨retry,record,attempt,flying,origin⟩
end LakeportSession.Supervisor.Driver
