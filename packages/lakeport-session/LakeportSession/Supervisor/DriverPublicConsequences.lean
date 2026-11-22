import LakeportSession.Supervisor.DriverPublicSlots
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety

/-! Public checked-boot consequences, part 2: profile admission and health,
reservation availability, pause-frame / cut-identity / candidate-slot
invariants, release/commit/Go payload lineage, and complete retry causal
history with bounds and readiness provenance for ack and managed retries.
Model proofs only; no runtime conformance, host liveness or scheduler claim. -/

/-! ## Profile admission and health -/

theorem profile_valid_parts (p : Profile) (grants : List Grant) (valid : p.valid grants = true) :
    grants.contains p.inputGrant = true ∧ grants.contains p.observerGrant = true ∧
    0 < p.maxAckAttempts ∧ 0 < p.maxDrainAttempts ∧ 0 < p.maxDeliveryAttempts ∧ 0 < p.maxCopyAttempts := by
  unfold Profile.valid at valid
  simp only [Bool.and_eq_true,decide_eq_true_eq] at valid
  obtain ⟨⟨⟨⟨⟨input,observer⟩,ack⟩,drain⟩,delivery⟩,copy⟩ := valid
  exact ⟨input,observer,ack,drain,delivery,copy⟩

theorem profile_invalid_of_zero_ack (p : Profile) (grants : List Grant) (zero : p.maxAckAttempts = 0) :
    p.valid grants = false := by
  cases valid : p.valid grants
  · rfl
  · have positive := (profile_valid_parts p grants valid).2.2.1
    omega

theorem profile_invalid_of_zero_copy (p : Profile) (grants : List Grant) (zero : p.maxCopyAttempts = 0) :
    p.valid grants = false := by
  cases valid : p.valid grants
  · rfl
  · have positive := (profile_valid_parts p grants valid).2.2.2.2.2
    omega

theorem profile_invalid_of_nonmember_input (p : Profile) (grants : List Grant)
    (absent : grants.contains p.inputGrant = false) : p.valid grants = false := by
  cases valid : p.valid grants
  · rfl
  · have present := (profile_valid_parts p grants valid).1
    rw [absent] at present
    cases present

/-- Actual `boot` refuses every invalid profile, including zero ack/copy maxima
and non-member grants; nothing is booted from it. -/
theorem boot_invalid_profile_denied (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (invalid : profile.valid grants = false) :
    boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .error .denied := by
  simp [boot,invalid]

/-- Actual `receive (.offer ...)` refuses an invalid candidate profile with no
state change, directive or action. -/
theorem receive_offer_invalid_profile (s : State) (candidate : Candidate) (profile : Profile)
    (invalid : profile.valid candidate.grants = false) :
    receive s (.offer candidate profile) = denied s .denied := by
  have refused : offerProfile s candidate profile = .error .denied := by
    simp [offerProfile,invalid]
  simp only [receive,refused]

theorem public_profile_health (initial : State) (events : List Event) (checked : CheckedBoot initial) :
    (trace initial events).core.grants.contains (trace initial events).profile.inputGrant = true ∧
    (trace initial events).core.grants.contains (trace initial events).profile.observerGrant = true ∧
    0 < (trace initial events).profile.maxAckAttempts ∧ 0 < (trace initial events).profile.maxDrainAttempts ∧
    0 < (trace initial events).profile.maxDeliveryAttempts ∧ 0 < (trace initial events).profile.maxCopyAttempts ∧
    (trace initial events).drainsLeft ≤ (trace initial events).profile.maxDrainChain ∧
    (trace initial events).core.reload.isSome = (trace initial events).profileSnapshot.isSome := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  have healthy := boot_trace_profile b a g bu c p ge q h po j pr initial events booted
  obtain ⟨input,observer,ack,drain,delivery,copy⟩ := profile_valid_parts _ _ healthy.current
  exact ⟨input,observer,ack,drain,delivery,copy,healthy.drainBound,healthy.presence⟩

/-- A duplicate host acknowledgement while an ack record is retained is the
exact stale denial: no second call, no state change. -/
theorem receive_duplicate_host_ack (s : State) (pub : Publication) (retained : s.retries.ack.isSome = true) :
    receive s (.hostAck pub) = denied s := by
  simp [receive,startAck,retained]

/-- A second-leg `remounted` reply is admitted only for the exact first-leg
token; any other token is the exact stale denial. -/
theorem receive_remounted_wrong_leg (s : State) (token : Token) (wrong : firstLeg s token = false) :
    receive s (.remounted token) = denied s := by
  simp [receive,wrong]

theorem after_rejection_waiting (attempts maximum : Nat) (within : attempts < maximum) :
    afterRejection attempts maximum = .waiting := by
  unfold afterRejection
  split
  · rfl
  · exact absurd within ‹_›

theorem after_rejection_exhausted (attempts maximum : Nat) (spent : ¬ attempts < maximum) :
    afterRejection attempts maximum = .exhausted := by
  unfold afterRejection
  split
  · exact absurd ‹_› spent
  · rfl

/-! ## Reservation availability -/

theorem public_reservation (initial : State) (events : List Event) (checked : CheckedBoot initial) :
    Reservation.Lifecycle (trace initial events).core.broker ∧ SupervisorReserve (trace initial events).core ∧
    (ownerIds (trace initial events).core.owned).Nodup ∧
    ownerIds (trace initial events).core.owned ⊆ tableIds (trace initial events).core.broker ∧
    tableIds (trace initial events).core.broker ⊆ ownerIds (trace initial events).core.owned ∧
    recordCount (trace initial events).core.broker + (pendingReservation (trace initial events).core).records ≤
      (trace initial events).core.broker.budget.records ∧
    retainedPayloadBytes (trace initial events).core.broker + (pendingReservation (trace initial events).core).bytes ≤
      (trace initial events).core.broker.budget.retainedPayloadBytes ∧
    (trace initial events).core.broker.table.length + (pendingReservation (trace initial events).core).entries ≤
      (trace initial events).core.broker.budget.entries := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  obtain ⟨nodup,forward,backward⟩ := boot_trace_owner_correspondence b a g bu c p ge q h po j pr initial events booted
  obtain ⟨records,bytes,entries⟩ := boot_trace_usage_and_pending b a g bu c p ge q h po j pr initial events booted
  exact ⟨boot_trace_lifecycle b a g bu c p ge q h po j pr initial events booted,
    boot_trace_reserve b a g bu c p ge q h po j pr initial events booted,
    nodup,forward,backward,records,bytes,entries⟩

/-! ## Pause frame, cut identity, await binding and candidate slots -/

theorem public_pause_cut_candidate (initial : State) (events : List Event) (checked : CheckedBoot initial) :
    LocalPausedInv (trace initial events).core ∧ CutIdentity (trace initial events).core ∧
    AwaitBinding (trace initial events).core ∧ ForeignPurpose (trace initial events).core ∧
    Calls.Exclusive (trace initial events).core ∧
    (∀ reply candidate, precandidatePending (trace initial events).core reply.token = some candidate →
      barredInstance (trace initial events).core (trace initial events).core.binding.instanceId = false →
      (acceptCall (trace initial events) reply).state.retries = (trace initial events).retries) := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  exact ⟨boot_trace_local_paused b a g bu c p ge q h po j pr initial events booted,
    boot_trace_cut_identity b a g bu c p ge q h po j pr initial events booted,
    boot_trace_await_binding b a g bu c p ge q h po j pr initial events booted,
    boot_trace_foreign b a g bu c p ge q h po j pr initial events booted,
    boot_trace_exclusive b a g bu c p ge q h po j pr initial events booted,
    fun reply candidate admitted authority =>
      boot_candidate_slots b a g bu c p ge q h po j pr initial events booted reply candidate admitted authority⟩

/-- Delivery cut invalidation: an offered or loaded candidate survives the
pre-cut invalidation unchanged; any other phase drops the reload and serves. -/
theorem invalidate_cut_keeps_precut (s : Supervisor.State) (precut : s.phase = .offered ∨ s.phase = .loaded) :
    invalidateCut s = s := by
  unfold invalidateCut
  rcases precut with offered | loaded
  · simp [offered]
  · simp [loaded]

theorem invalidate_cut_drops_cut (s : Supervisor.State) (offered : s.phase ≠ .offered) (loaded : s.phase ≠ .loaded) :
    (invalidateCut s).reload = none ∧ (invalidateCut s).phase = .serving := by
  unfold invalidateCut
  simp [offered,loaded]

/-! ## Release, commit, Go and call payload lineage -/

theorem public_payload_lineage (initial : State) (events : List Event) (checked : CheckedBoot initial) (event : Event) :
    (∀ go nonce, Directive.dispatchGo go nonce ∈ (eventStep (trace initial events) event).directives →
      ∃ copy, event = .external (.copied copy) ∧ go.origin = copy.origin ∧ nonce = copy.token.nonce ∧
        (trace initial events).core.copying = some copy ∧ copy.token.binding = (trace initial events).core.binding ∧
        lookup (trace initial events).core.broker go.origin = some copy.payload) ∧
    (∀ id, Action.commitBegin id ∈ (eventStep (trace initial events) event).actions →
      ∃ copy, event = .external (.copied copy)) ∧
    (∀ token, .call token ∈ (eventStep (trace initial events) event).directives →
      ∃ request, peekRequest (eventStep (trace initial events) event).state token = some request ∧ request.token = token) ∧
    (∀ id, id ∈ (eventStep (trace initial events) event).state.core.broker.released →
      id ∉ (trace initial events).core.broker.released →
      ∃ token presentedCommit count ready publication,
        event = .external (.presented token presentedCommit count ready) ∧
        matching (trace initial events).core token = true ∧ token.purpose = .presentationAck ∧
        (trace initial events).core.awaiting = some publication ∧
        publication.binding = (trace initial events).core.binding ∧ publication.presentation = presentedCommit ∧
        publication.origins.length = count ∧ id ∈ publication.origins ∧
        ∃ prior mint later retry, events = prior ++ mint :: later ∧
          .call token ∈ (eventStep (trace initial prior) mint).directives ∧
          retry.attempt = token ∧ retry.publication = publication ∧ AckCausalHistory initial (prior ++ [mint]) retry) := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  refine ⟨?_,?_,?_,?_⟩
  · intro go nonce emitted
    exact boot_event_go_payload b a g bu c p ge q h po j pr initial events booted event go nonce emitted
  · intro id member
    exact event_commit_message (trace initial events) event id member
  · intro token emitted
    exact boot_trace_call_request b a g bu c p ge q h po j pr initial events booted event token emitted
  · intro id released fresh
    obtain ⟨token,presentedCommit,count,ready,publication,prior,mint,later,retry,
      shape,matched,purpose,awaited,bound,presented,length,member,
      split,_,emitted,attempt,pubEq,_,_,history⟩ :=
      boot_newly_released_ack_lineage b a g bu c p ge q h po j pr initial events booted event id released fresh
    exact ⟨token,presentedCommit,count,ready,publication,shape,matched,purpose,awaited,bound,presented,length,member,
      prior,mint,later,retry,split,emitted,attempt,pubEq,history⟩

/-! ## Complete retry causal history, bounds and readiness provenance -/

/-- Ack: positive bounded count, attempt older than the frontier, actual admitted
source leg and causal history; `ready` only from an actual scoped resume; a
repeated flying attempt only from a fresh internal reissue after such a resume. -/
theorem public_ack_retry_history (initial : State) (events : List Event) (checked : CheckedBoot initial)
    (retry : AckRetry) (retained : (trace initial events).retries.ack = some retry) :
    0 < retry.attemptsIssued ∧ retry.attemptsIssued ≤ (trace initial events).profile.maxAckAttempts ∧
    retry.attempt.nonce < (trace initial events).core.nextNonce ∧
    (trace initial events).core.awaiting = some retry.publication ∧
    AckSeen initial events retry ∧ AckCausalHistory initial events retry ∧
    (retry.status = .ready → AckResumeOrigin initial events retry) ∧
    (retry.status = .flying → 1 < retry.attemptsIssued →
      AckReissueOrigin initial events retry ∧
      ∃ prior suffix previous, events = (prior ++ [.internal .ack]) ++ suffix ∧
        previous.status = .ready ∧ AckResumeOrigin initial prior previous ∧
        retry.attempt ≠ previous.attempt ∧ previous.attempt.nonce < retry.attempt.nonce ∧
        retry.attemptsIssued = previous.attemptsIssued + 1) := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  obtain ⟨positive,bounded,older⟩ := boot_trace_ack_history_bounds b a g bu c p ge q h po j pr initial events booted retry retained
  obtain ⟨ready,repeated⟩ := boot_trace_ack_readiness_history b a g bu c p ge q h po j pr initial events booted retry retained
  have live := boot_trace_slots_live b a g bu c p ge q h po j pr initial events booted
  refine ⟨positive,bounded,older,live.ack retry retained,
    boot_trace_ack_source b a g bu c p ge q h po j pr initial events booted retry retained,
    boot_trace_ack_causal_history b a g bu c p ge q h po j pr initial events booted retry retained,ready,?_⟩
  intro flying again
  have origin := repeated flying again
  refine ⟨origin,?_⟩
  obtain ⟨prior,suffix,previous,shape,stored,wasReady,past,resumed,progress,_⟩ := origin
  have before := ack_history_attempt_bound initial prior previous past
  obtain ⟨different,increasing⟩ := ack_reissue_fresh_token (trace initial prior) previous retry before progress
  have count : retry.attemptsIssued = previous.attemptsIssued + 1 := by
    obtain ⟨actual,found,_,_,_,equal,_,_⟩ := progress
    have same : actual = previous := Option.some.inj (found.symm.trans stored)
    subst actual
    rw [equal]
  exact ⟨prior,suffix,previous,shape,wasReady,resumed,different,increasing,count⟩

theorem managed_retry_limit (s : State) (counts : RetryCounts s) (kind : ManagedRetryClass) (retry : ManagedRetryRecord)
    (retained : managedRetry s kind = some retry) :
    0 < retry.attemptsIssued ∧ retry.attemptsIssued ≤ managedRetryLimit s.profile kind := by
  cases kind with
  | observer =>
    have stored : s.retries.drain.map observerRetryRecord = some retry := retained
    obtain ⟨r,found,equal⟩ := Option.map_eq_some_iff.mp stored
    subst equal
    exact counts.drain r found
  | delivery =>
    have stored : s.retries.delivery.map originRetryRecord = some retry := retained
    obtain ⟨r,found,equal⟩ := Option.map_eq_some_iff.mp stored
    subst equal
    exact counts.delivery r found
  | copy =>
    have stored : s.retries.copy.map originRetryRecord = some retry := retained
    obtain ⟨r,found,equal⟩ := Option.map_eq_some_iff.mp stored
    subst equal
    exact counts.copy r found

/-- Managed (drain observer, delivery, copy): the same complete history,
bound and readiness/reissue provenance as ack. -/
theorem public_managed_retry_history (initial : State) (events : List Event) (checked : CheckedBoot initial)
    (kind : ManagedRetryClass) (retry : ManagedRetryRecord) (retained : managedRetry (trace initial events) kind = some retry) :
    0 < retry.attemptsIssued ∧ retry.attemptsIssued ≤ managedRetryLimit (trace initial events).profile kind ∧
    retry.attempt.nonce < (trace initial events).core.nextNonce ∧
    ManagedCausalHistory initial kind events retry ∧
    (retry.status = .ready → ManagedResumeOrigin initial kind events retry) ∧
    (retry.status = .flying → 1 < retry.attemptsIssued →
      ManagedReissueOrigin initial kind events retry ∧
      ∃ prior event suffix previous, events = (prior ++ [event]) ++ suffix ∧
        previous.status = .ready ∧ ManagedResumeOrigin initial kind prior previous ∧
        retry.attempt ≠ previous.attempt) := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  have counts := boot_trace_counts b a g bu c p ge q h po j pr initial events booted
  obtain ⟨positive,bounded⟩ := managed_retry_limit _ counts kind retry retained
  obtain ⟨_,older⟩ := boot_trace_managed_history_bounds b a g bu c p ge q h po j pr initial events booted kind retry retained
  obtain ⟨ready,repeated⟩ := boot_trace_managed_readiness_history b a g bu c p ge q h po j pr initial events booted kind retry retained
  refine ⟨positive,bounded,older,
    boot_trace_managed_causal_history b a g bu c p ge q h po j pr initial events booted kind retry retained,ready,?_⟩
  intro flying again
  have origin := repeated flying again
  refine ⟨origin,?_⟩
  obtain ⟨prior,event,suffix,previous,shape,_,wasReady,past,resumed,progress,_⟩ := origin
  have before := managed_history_attempt_bound initial kind prior previous past
  exact ⟨prior,event,suffix,previous,shape,wasReady,resumed,
    managed_reissue_fresh_token (trace initial prior) kind event previous retry before progress⟩
end LakeportSession.Supervisor.Driver
