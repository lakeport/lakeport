import LakeportSession.Supervisor.DriverAckReadinessHistory
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Public checked-boot consequences, part 1: target safety, exact two-way
slot/kernel pending correspondence and public query agreement. Every statement
is over the actual `boot`, `receive`, `executeInternal`/`eventStep` and `trace`
functions; this is a model proof, not a runtime conformance receipt. -/

/-- The state is literally the `.ok` result of the actual checked `boot`. -/
def CheckedBoot (initial : State) : Prop :=
  ∃ (binding : Binding) (artifact : Artifact) (grants : List Grant) (budget : Budget) (commit : AppCommitId)
    (presentation : PresentationCommitId) (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile),
    boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial

theorem checked_boot_intro (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    CheckedBoot initial :=
  ⟨binding,artifact,grants,budget,commit,presentation,generation,queueEmpty,hostIdle,policy,jobsLeft,profile,booted⟩

/-! ## Logical non-barred target safety -/

theorem public_targets_live (initial : State) (events : List Event) (checked : CheckedBoot initial) :
    (∀ flight, (trace initial events).core.flight = some flight →
      barredInstance (trace initial events).core flight.token.binding.instanceId = false) ∧
    (∀ copy, (trace initial events).core.copying = some copy →
      barredInstance (trace initial events).core copy.token.binding.instanceId = false) := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  exact ⟨boot_trace_pending_targets_live b a g bu c p ge q h po j pr initial events booted,
    boot_trace_copy_targets_live b a g bu c p ge q h po j pr initial events booted⟩

theorem event_safe (s : State) (event : Event) : Safe s (eventStep s event) := by
  cases event with
  | external message => exact receive_safe s message
  | internal intent => exact internal_safe s intent

/-- Every directive emitted by any next step (operational call, patch, copy
payload, Go dispatch, teardown) passes the logical target policy against the
published state, and the broker is exactly the replay of the emitted actions. -/
theorem public_step_directives_safe (s : State) (event : Event) :
    targetsAllowed (eventStep s event).state.core (eventStep s event).directives = true ∧
    (eventStep s event).state.core.broker = LakeportSession.run s.core.broker (eventStep s event).actions :=
  event_safe s event

/-! ## Exact two-way slot ↔ kernel pending-state correspondence -/

theorem public_ack_slot_exact (initial : State) (events : List Event) (checked : CheckedBoot initial) (token : Token) :
    (∃ retry, (trace initial events).retries.ack = some retry ∧ retry.status = .flying ∧ retry.attempt = token) ↔
    (∃ flight, (trace initial events).core.flight = some flight ∧ flight.token = token ∧ token.purpose = .presentationAck) := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  have slots := boot_trace_slot_flight b a g bu c p ge q h po j pr initial events booted
  have intent := boot_trace_pending_ack_intent b a g bu c p ge q h po j pr initial events booted
  constructor
  · rintro ⟨retry,stored,flying,attempt⟩
    obtain ⟨flight,pending,same,purpose⟩ := slots.ack retry stored flying
    refine ⟨flight,pending,same.trans attempt,?_⟩
    rw [← attempt,← same]
    exact purpose
  · rintro ⟨flight,pending,same,purpose⟩
    obtain ⟨retry,stored,attempt,flying⟩ := intent flight pending (by rw [same]; exact purpose)
    exact ⟨retry,stored,flying,attempt.trans same⟩

theorem public_drain_slot_exact (initial : State) (events : List Event) (checked : CheckedBoot initial) (token : Token) :
    (∃ retry, (trace initial events).retries.drain = some retry ∧ retry.status = .flying ∧ retry.attempt = token) ↔
    (∃ flight, (trace initial events).core.flight = some flight ∧ flight.token = token ∧ token.purpose = .drainObserver) := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  have slots := boot_trace_slot_flight b a g bu c p ge q h po j pr initial events booted
  have intent := boot_trace_pending_drain_intent b a g bu c p ge q h po j pr initial events booted
  constructor
  · rintro ⟨retry,stored,flying,attempt⟩
    obtain ⟨flight,pending,same,purpose⟩ := slots.drain retry stored flying
    refine ⟨flight,pending,same.trans attempt,?_⟩
    rw [← attempt,← same]
    exact purpose
  · rintro ⟨flight,pending,same,purpose⟩
    obtain ⟨retry,stored,attempt,flying⟩ := intent flight pending (by rw [same]; exact purpose)
    exact ⟨retry,stored,flying,attempt.trans same⟩

theorem public_delivery_slot_exact (initial : State) (events : List Event) (checked : CheckedBoot initial)
    (token : Token) (origin : OriginId) :
    (∃ retry, (trace initial events).retries.delivery = some retry ∧ retry.status = .flying ∧
      retry.attempt = token ∧ retry.origin = origin) ↔
    (∃ flight, (trace initial events).core.flight = some flight ∧ flight.token = token ∧
      token.purpose = .delivery ∧ flight.delivery = some origin) := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  have slots := boot_trace_slot_flight b a g bu c p ge q h po j pr initial events booted
  have intent := boot_trace_pending_delivery_intent b a g bu c p ge q h po j pr initial events booted
  constructor
  · rintro ⟨retry,stored,flying,attempt,originEq⟩
    obtain ⟨flight,pending,same,purpose,delivered⟩ := slots.delivery retry stored flying
    refine ⟨flight,pending,same.trans attempt,?_,?_⟩
    · rw [← attempt,← same]
      exact purpose
    · rw [delivered,originEq]
  · rintro ⟨flight,pending,same,purpose,delivered⟩
    obtain ⟨retry,stored,attempt,flying⟩ := intent flight pending (by rw [same]; exact purpose)
    obtain ⟨other,pending',same',purpose',delivered'⟩ := slots.delivery retry stored flying
    have equal : other = flight := Option.some.inj (pending'.symm.trans pending)
    subst equal
    exact ⟨retry,stored,flying,attempt.trans same,Option.some.inj (delivered'.symm.trans delivered)⟩

theorem public_copy_slot_exact (initial : State) (events : List Event) (checked : CheckedBoot initial)
    (token : Token) (origin : OriginId) :
    (∃ retry, (trace initial events).retries.copy = some retry ∧ retry.status = .flying ∧
      retry.attempt = token ∧ retry.origin = origin) ↔
    (∃ copy, (trace initial events).core.copying = some copy ∧ copy.token = token ∧ copy.origin = origin) := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  have slots := boot_trace_slot_flight b a g bu c p ge q h po j pr initial events booted
  have intent := boot_trace_pending_copy_intent b a g bu c p ge q h po j pr initial events booted
  constructor
  · rintro ⟨retry,stored,flying,attempt,originEq⟩
    obtain ⟨copy,present,same,copied⟩ := slots.copy retry stored flying
    exact ⟨copy,present,same.trans attempt,copied.trans originEq⟩
  · rintro ⟨copy,present,same,copied⟩
    obtain ⟨retry,stored,attempt,originEq,flying⟩ := intent copy present
    exact ⟨retry,stored,flying,attempt.trans same,originEq.trans copied⟩

/-! ## Public query agreement -/

/-- A retained non-flying record (waiting, ready or exhausted) never has a
kernel pending call of its class: public status cannot hide a live call. -/
theorem public_idle_records_no_call (initial : State) (events : List Event) (checked : CheckedBoot initial) :
    (∀ retry, (trace initial events).retries.ack = some retry → retry.status ≠ .flying →
      ∀ flight, (trace initial events).core.flight = some flight → flight.token.purpose ≠ .presentationAck) ∧
    (∀ retry, (trace initial events).retries.drain = some retry → retry.status ≠ .flying →
      ∀ flight, (trace initial events).core.flight = some flight → flight.token.purpose ≠ .drainObserver) ∧
    (∀ retry, (trace initial events).retries.delivery = some retry → retry.status ≠ .flying →
      ∀ flight, (trace initial events).core.flight = some flight → flight.token.purpose ≠ .delivery) ∧
    (∀ retry, (trace initial events).retries.copy = some retry → retry.status ≠ .flying →
      (trace initial events).core.copying = none) := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  have ack := boot_trace_pending_ack_intent b a g bu c p ge q h po j pr initial events booted
  have drain := boot_trace_pending_drain_intent b a g bu c p ge q h po j pr initial events booted
  have delivery := boot_trace_pending_delivery_intent b a g bu c p ge q h po j pr initial events booted
  have copy := boot_trace_pending_copy_intent b a g bu c p ge q h po j pr initial events booted
  refine ⟨?_,?_,?_,?_⟩
  · intro retry stored idle flight pending purpose
    obtain ⟨other,stored',_,flying⟩ := ack flight pending purpose
    have equal : retry = other := Option.some.inj (stored.symm.trans stored')
    subst equal
    exact idle flying
  · intro retry stored idle flight pending purpose
    obtain ⟨other,stored',_,flying⟩ := drain flight pending purpose
    have equal : retry = other := Option.some.inj (stored.symm.trans stored')
    subst equal
    exact idle flying
  · intro retry stored idle flight pending purpose
    obtain ⟨other,stored',_,flying⟩ := delivery flight pending purpose
    have equal : retry = other := Option.some.inj (stored.symm.trans stored')
    subst equal
    exact idle flying
  · intro retry stored idle
    cases present : (trace initial events).core.copying with
    | none => rfl
    | some copied =>
      obtain ⟨other,stored',_,_,flying⟩ := copy copied present
      have equal : retry = other := Option.some.inj (stored.symm.trans stored')
      subst equal
      exact False.elim (idle flying)

theorem not_pending_contains_false (s : State) (key : RetryKey) (absent : key ∉ pendingRetryKeys s) :
    (pendingRetryKeys s).contains key = false := by
  cases contained : (pendingRetryKeys s).contains key
  · rfl
  · exact absurd (List.contains_iff_mem.mp contained) absent

theorem not_waiting_not_pending (s : State) (key : RetryKey) (absent : key ∉ waitingKeys s) :
    key ∉ pendingRetryKeys s := fun member => absent ((pending_key_exact s key).mp member).1

/-- Visible parking: exhausted records are never published as waiting or
resumable keys, and any resume of them is the exact stale denial. -/
theorem public_ack_exhausted_parked (s : State) (retry : AckRetry)
    (stored : s.retries.ack = some retry) (exhausted : retry.status = .exhausted) :
    retry.key ∉ waitingKeys s ∧ retry.key ∉ pendingRetryKeys s ∧ resume s retry.key = denied s .stale := by
  have absent : retry.key ∉ waitingKeys s := by
    intro member
    obtain ⟨other,stored',waiting,_⟩ := waiting_ack s _ _ _ member
    have equal : retry = other := Option.some.inj (stored.symm.trans stored')
    subst equal
    rw [exhausted] at waiting
    cases waiting
  have notPending := not_waiting_not_pending s _ absent
  exact ⟨absent,notPending,resume_wrong_exact s _ (not_pending_contains_false s _ notPending)⟩

theorem public_drain_exhausted_parked (s : State) (retry : DrainRetry)
    (stored : s.retries.drain = some retry) (exhausted : retry.status = .exhausted) :
    retry.key ∉ waitingKeys s ∧ retry.key ∉ pendingRetryKeys s ∧ resume s retry.key = denied s .stale := by
  have absent : retry.key ∉ waitingKeys s := by
    intro member
    obtain ⟨other,stored',waiting,_⟩ := waiting_drain s _ _ member
    have equal : retry = other := Option.some.inj (stored.symm.trans stored')
    subst equal
    rw [exhausted] at waiting
    cases waiting
  have notPending := not_waiting_not_pending s _ absent
  exact ⟨absent,notPending,resume_wrong_exact s _ (not_pending_contains_false s _ notPending)⟩

theorem public_delivery_exhausted_parked (s : State) (retry : OriginRetry)
    (stored : s.retries.delivery = some retry) (exhausted : retry.status = .exhausted) :
    retry.deliveryKey ∉ waitingKeys s ∧ retry.deliveryKey ∉ pendingRetryKeys s ∧
      resume s retry.deliveryKey = denied s .stale := by
  have absent : retry.deliveryKey ∉ waitingKeys s := by
    intro member
    obtain ⟨other,stored',waiting,_⟩ := waiting_delivery s _ _ _ member
    have equal : retry = other := Option.some.inj (stored.symm.trans stored')
    subst equal
    rw [exhausted] at waiting
    cases waiting
  have notPending := not_waiting_not_pending s _ absent
  exact ⟨absent,notPending,resume_wrong_exact s _ (not_pending_contains_false s _ notPending)⟩

theorem public_copy_exhausted_parked (s : State) (retry : OriginRetry)
    (stored : s.retries.copy = some retry) (exhausted : retry.status = .exhausted) :
    retry.copyKey ∉ waitingKeys s ∧ retry.copyKey ∉ pendingRetryKeys s ∧
      resume s retry.copyKey = denied s .stale := by
  have absent : retry.copyKey ∉ waitingKeys s := by
    intro member
    obtain ⟨other,stored',waiting,_⟩ := waiting_copy s _ _ _ member
    have equal : retry = other := Option.some.inj (stored.symm.trans stored')
    subst equal
    rw [exhausted] at waiting
    cases waiting
  have notPending := not_waiting_not_pending s _ absent
  exact ⟨absent,notPending,resume_wrong_exact s _ (not_pending_contains_false s _ notPending)⟩

/-- The readiness port is single-shot and scoped: it never issues work, never
changes the kernel, never changes issued counts, denies non-pending keys exactly,
and an admitted key is no longer resumable afterwards. -/
theorem public_resume_port (s : State) (key : RetryKey) :
    (resume s key).state.core = s.core ∧ (resume s key).directives = [] ∧ (resume s key).actions = [] ∧
    issuedCounts (resume s key).state = issuedCounts s ∧
    ((pendingRetryKeys s).contains key = false → resume s key = denied s .stale) ∧
    ((pendingRetryKeys s).contains key = true → key ∉ pendingRetryKeys (resume s key).state) := by
  obtain ⟨core,directives,actions⟩ := resume_no_work s key
  exact ⟨core,directives,actions,resume_counts s key,resume_wrong_exact s key,resume_once s key⟩

/-- Public call view agreement: the bridge-visible view is exactly the kernel's
current flight for that full token; control authority implies a zero-command
grant, and domain authority is a currently retained grant of an effectful purpose. -/
theorem public_peek_call (s : State) (token : Token) (view : CallView) (found : peekCall s token = some view) :
    s.core.flight = some view.flight ∧ view.flight.token = token ∧
    (view.authority = .effectsDenied → view.flight.grant.maxCommands = 0) ∧
    (∀ grant, view.authority = .domain grant → grant = view.flight.grant ∧ s.core.grants.contains grant = true) := by
  unfold peekCall at found
  cases pending : s.core.flight with
  | none =>
    simp [Supervisor.peekCall,pending,Option.filter] at found
  | some flight =>
    by_cases same : flight.token = token
    · subst same
      have kernel : Supervisor.peekCall s.core flight.token = some flight := by
        simp [Supervisor.peekCall,pending,Option.filter]
      cases authority : authorityFor flight with
      | domain grant =>
        simp only [kernel,authority] at found
        split at found
        · rename_i retained
          cases found
          have grantEq : grant = flight.grant := by
            unfold authorityFor at authority
            split at authority <;> first | (cases authority; rfl) | cases authority
          refine ⟨by first | rfl | exact pending,rfl,?_,?_⟩
          · intro control
            cases control
          · intro other domain
            cases domain
            exact ⟨grantEq,retained⟩
        · cases found
      | effectsDenied =>
        simp only [kernel,authority] at found
        split at found
        · rename_i zero
          cases found
          refine ⟨by first | rfl | exact pending,rfl,?_,?_⟩
          · intro _
            exact beq_iff_eq.mp zero
          · intro other domain
            cases domain
        · cases found
    · have kernel : Supervisor.peekCall s.core token = none := by
        simp [Supervisor.peekCall,pending,Option.filter,same]
      simp [kernel] at found
end LakeportSession.Supervisor.Driver
