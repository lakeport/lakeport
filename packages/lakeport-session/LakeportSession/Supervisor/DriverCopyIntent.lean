import LakeportSession.Supervisor.DriverCopyKeepRetained
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Current retained Copy has the exact currently flying copy intent. This is
coordinator state correspondence, not proof of a physical host copy. -/
def PendingCopyIntent (s : State) : Prop :=
  ∀ copy, s.core.copying = some copy →
    ∃ retry, s.retries.copy = some retry ∧ retry.attempt = copy.token ∧ retry.origin = copy.origin ∧ retry.status = .flying

theorem event_pending_copy_intent (s : State) (event : Event) (old : PendingCopyIntent s)
    (support : CopyEligibilityContext s) : PendingCopyIntent (eventStep s event).state := by
  intro copy pending
  have after := event_copy_eligibility_context s event support
  rcases event_copy_intent_origin s event copy pending with inherited | issued
  · obtain ⟨retry,record,attempt,origin,flying⟩ := old copy inherited
    have kept := inherited_flying_copy_record s event copy retry inherited pending record attempt origin flying
      support.authority.support.binding after.authority.support.binding after.authority.live after.eligible
    exact ⟨retry,kept,attempt,origin,flying⟩
  · exact issued

structure CopyIntentContext (s : State) : Prop where
  eligibility : CopyEligibilityContext s
  intent : PendingCopyIntent s

theorem event_copy_intent_context (s : State) (event : Event) (old : CopyIntentContext s) : CopyIntentContext (eventStep s event).state :=
  ⟨event_copy_eligibility_context s event old.eligibility,event_pending_copy_intent s event old.intent old.eligibility⟩

theorem trace_copy_intent_context (s : State) (events : List Event) (old : CopyIntentContext s) : CopyIntentContext (trace s events) := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_copy_intent_context s event old)

/-- Full-token and origin inverse for every retained Copy after arbitrary actual
checked-boot events. Creation, authority, eligibility and inherited flying-slot
preservation are internally derived; host physical copying is a separate gate. -/
theorem boot_trace_pending_copy_intent (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    PendingCopyIntent (trace initial events) := by
  have eligibility := boot_trace_copy_eligibility_context binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted
  have seed : PendingCopyIntent initial := by
    unfold boot at booted
    split at booted
    · simp only [Except.ok.injEq] at booted
      subst initial
      intro copy stored
      cases stored
    · simp at booted
  exact (trace_copy_intent_context initial events ⟨eligibility,seed⟩).intent
end LakeportSession.Supervisor.Driver
