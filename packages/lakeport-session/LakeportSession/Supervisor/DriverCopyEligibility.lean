import LakeportSession.Supervisor.DriverCopyJournalEvents
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Retained-origin journal eligibility, separate from physical copying and
from a retained flying retry record. -/
def CopyEligible (s : Supervisor.State) : Prop :=
  ∀ copy, s.copying = some copy → eligible s.broker copy.origin = true

theorem event_copy_eligible (s : State) (event : Event) (support : CopyTargetSupport s)
    (slots : SlotLive s) (old : CopyEligible s.core) : CopyEligible (eventStep s event).state.core := by
  intro copy pending
  rcases event_copy_intent_origin s event copy pending with inherited | issued
  · rw [event_copy_eligible_frame s event support copy copy.origin pending]
    exact old copy inherited
  · obtain ⟨retry,record,attempt,origin,flying⟩ := issued
    have live := (event_slots_live s event slots).copy retry record
    rw [origin] at live
    exact live

structure CopyEligibilityContext (s : State) : Prop where
  authority : CopyAuthorityContext s
  slots : SlotLive s
  eligible : CopyEligible s.core

theorem event_copy_eligibility_context (s : State) (event : Event) (old : CopyEligibilityContext s) :
    CopyEligibilityContext (eventStep s event).state :=
  ⟨event_copy_authority_context s event old.authority,event_slots_live s event old.slots,
   event_copy_eligible s event old.authority.support old.slots old.eligible⟩

theorem trace_copy_eligibility_context (s : State) (events : List Event) (old : CopyEligibilityContext s) :
    CopyEligibilityContext (trace s events) := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_copy_eligibility_context s event old)

theorem boot_trace_copy_eligibility_context (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    CopyEligibilityContext (trace initial events) := by
  have support : CopyTargetSupport initial :=
    ⟨boot_trace_copy_binding binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
     boot_profile_healthy binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial booted,
     boot_trace_local_paused binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
     boot_trace_exclusive binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted⟩
  have authority : CopyAuthorityContext initial :=
    ⟨support,
     boot_trace_cut_identity binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
     boot_trace_copy_targets_live binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted⟩
  have seed : CopyEligible initial.core := by
    unfold boot at booted
    split at booted
    · simp only [Except.ok.injEq] at booted
      subst initial
      intro copy stored
      cases stored
    · simp at booted
  exact trace_copy_eligibility_context initial events
    ⟨authority,boot_trace_slots_live binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,seed⟩

/-- Checked boot internally supplies authority, phase, profile and slot support;
no current Copy eligibility premise is supplied by a host. -/
theorem boot_trace_copy_eligible (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    CopyEligible (trace initial events).core :=
  (boot_trace_copy_eligibility_context binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted).eligible
end LakeportSession.Supervisor.Driver
