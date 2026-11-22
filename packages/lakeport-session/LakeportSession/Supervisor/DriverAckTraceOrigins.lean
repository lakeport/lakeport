import LakeportSession.Supervisor.DriverAckOrigins
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem receive_ack_origin (s : State) (message : External) (retry : AckRetry)
    (retained : (receive s message).state.retries.ack = some retry) :
    AckInheritedRetry s retry ∨ AckBirthEvent s (.external message) retry := by
  cases message
  case hostAck pub => exact receive_host_ack_origin s pub retry retained
  case remounted token => exact receive_remounted_ack_origin s token retry retained
  all_goals
    apply Or.inl
    refine receive_ack_inherited_other s _ ?_ ?_ retry retained
    all_goals intros; simp

theorem event_ack_origin (s : State) (event : Event) (retry : AckRetry)
    (retained : (eventStep s event).state.retries.ack = some retry) :
    AckInheritedRetry s retry ∨ AckBirthEvent s event retry := by
  cases event with
  | external message => exact receive_ack_origin s message retry retained
  | internal intent => exact Or.inl (internal_ack_inherited s intent retry retained)

/-- An actual earlier admitted host leg, with the original full source and
Publication retained across any number of checked fresh retry attempts. -/
def AckSeen (initial : State) (events : List Event) (retry : AckRetry) : Prop :=
  ∃ prior event later first,
    events = prior ++ event :: later ∧ AckBirthEvent (trace initial prior) event first ∧
      retry.source = first.source ∧ retry.publication = first.publication

theorem trace_ack_origin (initial : State) (events : List Event) (retry : AckRetry)
    (retained : (trace initial events).retries.ack = some retry) :
    AckInheritedRetry initial retry ∨ AckSeen initial events retry := by
  induction events generalizing initial with
  | nil => exact Or.inl ⟨retry,retained,rfl,rfl⟩
  | cons event rest ih =>
    rcases ih (eventStep initial event).state retained with inherited | seen
    · obtain ⟨middle,stored,source,pub⟩ := inherited
      rcases event_ack_origin initial event middle stored with original | born
      · obtain ⟨previous,old,firstSource,firstPub⟩ := original
        exact Or.inl ⟨previous,old,source.trans firstSource,pub.trans firstPub⟩
      · exact Or.inr ⟨[],event,rest,middle,rfl,born,source,pub⟩
    · obtain ⟨prior,sourceEvent,later,first,decomposition,born,source,pub⟩ := seen
      apply Or.inr
      refine ⟨event :: prior,sourceEvent,later,first,?_,born,source,pub⟩
      rw [decomposition]
      rfl

theorem boot_trace_ack_source (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (retry : AckRetry) (retained : (trace initial events).retries.ack = some retry) :
    AckSeen initial events retry := by
  have empty : initial.retries.ack = none := by
    unfold boot at booted
    split at booted
    · simp only [Except.ok.injEq] at booted
      subst initial
      rfl
    · simp at booted
  rcases trace_ack_origin initial events retry retained with inherited | seen
  · obtain ⟨previous,stored,source,pub⟩ := inherited
    rw [empty] at stored
    cases stored
  · exact seen
end LakeportSession.Supervisor.Driver
