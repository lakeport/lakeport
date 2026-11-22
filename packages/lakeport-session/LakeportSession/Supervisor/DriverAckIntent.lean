import LakeportSession.Supervisor.DriverAckKeepRetained
import LakeportSession.Supervisor.DriverAckPendingMint
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

/-- Reverse correspondence for the ack retry class only. Other call purposes
and retained Copy authority have separate completeness obligations. -/
def PendingAckIntent (s : State) : Prop :=
  ∀ flight, s.core.flight = some flight → flight.token.purpose = .presentationAck →
    ∃ retry, s.retries.ack = some retry ∧ retry.attempt = flight.token ∧ retry.status = .flying

theorem event_pending_ack_intent (s : State) (event : Event) (old : PendingAckIntent s)
    (slots : SlotFlight s) (liveSlots : SlotLive s) (health : LocalPausedInv s.core)
    (foreign : ForeignPurpose s.core) (live : PendingTargetsLive s.core) :
    PendingAckIntent (eventStep s event).state := by
  intro flight pending purpose
  have afterForeign := event_foreign s event foreign
  have afterLive := event_pending_targets_live s event live
  rcases event_ack_pending_mint s event flight pending purpose with inherited | issued
  · obtain ⟨previous,before,same⟩ := inherited
    have oldPurpose : previous.token.purpose = .presentationAck := by rw [←same]; exact purpose
    obtain ⟨retry,record,attempt,flying⟩ := old previous before oldPurpose
    have kept := inherited_flying_ack_record s event previous flight retry before pending same purpose record flying slots liveSlots health foreign afterForeign afterLive
    exact ⟨retry,kept,attempt.trans same.symm,flying⟩
  · obtain ⟨site,called⟩ := issued
    obtain ⟨pub,retry,actual,record,held,attempt,publication,flying,same⟩ := event_ack_call_link s event flight.token site called
    exact ⟨retry,record,attempt,flying⟩

structure AckIntentContext (s : State) : Prop where
  support : SlotContext s
  liveSlots : SlotLive s
  pendingLive : PendingTargetsLive s.core
  intent : PendingAckIntent s

theorem event_ack_intent_context (s : State) (event : Event) (old : AckIntentContext s) :
    AckIntentContext (eventStep s event).state :=
  ⟨event_slot_context s event old.support,event_slots_live s event old.liveSlots,
    event_pending_targets_live s event old.pendingLive,
    event_pending_ack_intent s event old.intent old.support.slots old.liveSlots old.support.paused old.support.foreign old.pendingLive⟩

theorem trace_ack_intent_context (s : State) (events : List Event) (old : AckIntentContext s) :
    AckIntentContext (trace s events) := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_ack_intent_context s event old)

/-- Current pending presentationAck calls have a currently retained flying retry
with the exact full token, across arbitrary checked external/internal events. -/
theorem boot_trace_pending_ack_intent (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    PendingAckIntent (trace initial events) := by
  have support : SlotContext initial :=
    ⟨boot_trace_slot_flight binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_trace_exclusive binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_trace_foreign binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_profile_healthy binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial booted,
      boot_trace_cut_identity binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_trace_local_paused binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted⟩
  have seedIntent : PendingAckIntent initial := by
    unfold boot at booted
    split at booted
    · simp only [Except.ok.injEq] at booted
      subst initial
      intro flight pending purpose
      cases pending
    · simp at booted
  have context : AckIntentContext initial :=
    ⟨support,
      boot_trace_slots_live binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_trace_pending_targets_live binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      seedIntent⟩
  exact (trace_ack_intent_context initial events context).intent
end LakeportSession.Supervisor.Driver
