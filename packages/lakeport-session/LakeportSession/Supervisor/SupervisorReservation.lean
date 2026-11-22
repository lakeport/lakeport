import LakeportSession.Supervisor.BrokerCredits
import LakeportSession.Supervisor.JournalEmbedding
import LakeportSession.Supervisor.OwnerBatch
namespace LakeportSession.Supervisor.Reservation
set_option autoImplicit false

def callReservation (purpose : Purpose) (grant : Grant) : LakeportSession.Supervisor.Reservation :=
  if purpose == .input || purpose == .delivery || purpose == .drainObserver then grantReservation grant else ⟨0,0,0⟩

def pendingReservation (s : State) : LakeportSession.Supervisor.Reservation :=
  (s.flight.map Flight.reservation).getD ⟨0,0,0⟩

def PendingBound (s : State) : Prop :=
  (reserved s).records + (pendingReservation s).records ≤ s.broker.budget.records ∧
  (reserved s).bytes + (pendingReservation s).bytes ≤ s.broker.budget.retainedPayloadBytes ∧
  (reserved s).entries + (pendingReservation s).entries ≤ s.broker.budget.entries

/-- Actual-state ownership has no phantom entries; only internal batch plans may
extend owners before enrollment. All components are proved from transitions. -/
structure SupervisorReserve (s : State) : Prop where
  journal_plan : ResourcePlan s.owned s.broker
  registered : ownerIds s.owned ⊆ tableIds s.broker
  flight_reservation : ∀ f, s.flight = some f → f.reservation = callReservation f.token.purpose f.grant
  pending_bound : PendingBound s

theorem reserved_fold (owners : List Owned) (initial : LakeportSession.Supervisor.Reservation) :
    owners.foldl (fun r o => ⟨r.records + 6,r.bytes + o.grant.maxCommandBytes + o.grant.maxCompletionBytes,r.entries + 1⟩) initial =
    ⟨initial.records + 6 * owners.length,initial.bytes + lifetimeBytes owners,initial.entries + owners.length⟩ := by
  induction owners generalizing initial with
  | nil => cases initial; simp [lifetimeBytes,commandAllowance,completionAllowance]
  | cons o rest ih =>
    simp only [List.foldl_cons]
    rw [ih]
    congr 1 <;> simp only [List.length_cons,lifetimeBytes,commandAllowance,completionAllowance,List.map_cons,List.sum_cons] <;> omega

theorem reserved_eq (s : State) : reserved s = ⟨6 * s.owned.length,lifetimeBytes s.owned,s.owned.length⟩ := by
  unfold reserved
  simpa only [Nat.zero_add] using reserved_fold s.owned ⟨0,0,0⟩

theorem bootstrap_supervisor_reserve (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) :
    SupervisorReserve (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) := by
  exact {
    journal_plan := resource_plan_init budget
    registered := by simp [ownerIds,tableIds,bootstrap]
    flight_reservation := by intro f pending; cases pending
    pending_bound := by simp [PendingBound,reserved_eq,pendingReservation,bootstrap,lifetimeBytes,commandAllowance,completionAllowance] }

theorem reserve_frame (s next : State) (h : SupervisorReserve s)
    (owners : next.owned = s.owned) (broker : next.broker = s.broker) (flight : next.flight = s.flight) : SupervisorReserve next := by
  exact {
    journal_plan := by simpa only [owners,broker] using h.journal_plan
    registered := by simpa only [owners,broker] using h.registered
    flight_reservation := by
      intro f pending
      exact h.flight_reservation f (flight.symm.trans pending)
    pending_bound := by simpa only [PendingBound,reserved,pendingReservation,owners,broker,flight] using h.pending_bound }

theorem reserve_zero_pending (next : State) (plan : ResourcePlan next.owned next.broker)
    (registered : ownerIds next.owned ⊆ tableIds next.broker)
    (correct : ∀ f, next.flight = some f → f.reservation = callReservation f.token.purpose f.grant)
    (zero : pendingReservation next = ⟨0,0,0⟩) : SupervisorReserve next := by
  exact {
    journal_plan := plan
    registered := registered
    flight_reservation := correct
    pending_bound := by
      simpa only [PendingBound,reserved_eq,zero,Nat.add_zero] using
        (show 6 * next.owned.length ≤ next.broker.budget.records ∧ lifetimeBytes next.owned ≤ next.broker.budget.retainedPayloadBytes ∧ next.owned.length ≤ next.broker.budget.entries from
          ⟨plan.record_budget,plan.byte_budget,plan.entry_budget⟩) }

theorem reserve_idle (next : State) (plan : ResourcePlan next.owned next.broker)
    (registered : ownerIds next.owned ⊆ tableIds next.broker) (empty : next.flight = none) : SupervisorReserve next := by
  apply reserve_zero_pending next plan registered
  · intro f pending
    rw [empty] at pending
    cases pending
  · simp [pendingReservation,empty]

theorem reserve_minted (s next : State) (h : SupervisorReserve s) (f : Flight)
    (owners : next.owned = s.owned) (broker : next.broker = s.broker) (flight : next.flight = some f)
    (correct : f.reservation = callReservation f.token.purpose f.grant) (capacityChecked : capacity s f.reservation = true) :
    SupervisorReserve next := by
  exact {
    journal_plan := by simpa only [owners,broker] using h.journal_plan
    registered := by simpa only [owners,broker] using h.registered
    flight_reservation := by
      intro current pending
      have same := Option.some.inj (flight.symm.trans pending)
      subst current
      exact correct
    pending_bound := by
      have guards := capacityChecked
      simp only [capacity,Bool.and_eq_true] at guards
      have records := of_decide_eq_true guards.1.1
      have bytes := of_decide_eq_true guards.1.2
      have entries := of_decide_eq_true guards.2
      have reserveSame : reserved next = reserved s := by unfold reserved; rw [owners]
      have pendingSame : pendingReservation next = f.reservation := by simp [pendingReservation,flight]
      unfold PendingBound
      rw [reserveSame,pendingSame,broker]
      exact ⟨records,bytes,entries⟩ }

theorem reserve_begin (s : State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) (h : SupervisorReserve s) :
    SupervisorReserve (beginCall s purpose bytes grant).state := by
  unfold beginCall
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_minted s _ h _ rfl rfl rfl (by simp_all [callReservation]) (by simp_all))
    | split
    | dsimp only

theorem domain_reservation (purpose : Purpose) (grant : Grant)
    (domain : purpose = .input ∨ purpose = .delivery ∨ purpose = .drainObserver) :
    callReservation purpose grant = grantReservation grant := by
  rcases domain with rfl | rfl | rfl <;> rfl

theorem checked_domain_purpose (purpose : Purpose)
    (checked : ¬(purpose != .input && purpose != .delivery && purpose != .drainObserver) = true) :
    purpose = .input ∨ purpose = .delivery ∨ purpose = .drainObserver := by
  cases purpose <;> simp_all

theorem pending_grant_headroom (s : State) (f : Flight) (h : SupervisorReserve s) (pending : s.flight = some f)
    (domain : f.token.purpose = .input ∨ f.token.purpose = .delivery ∨ f.token.purpose = .drainObserver) :
    GrantHeadroom s f.grant := by
  have correct := h.flight_reservation f pending
  rw [domain_reservation f.token.purpose f.grant domain] at correct
  have loan : pendingReservation s = f.reservation := by simp [pendingReservation,pending]
  have bounds := h.pending_bound
  unfold PendingBound at bounds
  rw [reserved_eq,loan,correct] at bounds
  simpa only [GrantHeadroom,grantReservation] using bounds

/-- Actual positive-copy preflight: the bounded returned batch uses the grant
reserved before its call. Publication/binding metadata does not allocate a new
budget or make an unregistered command owner authoritative. -/
theorem reserve_accepted_outcome (s : State) (f : Flight) (a : Accepted) (produced following : State)
    (h : SupervisorReserve s) (pending : s.flight = some f)
    (domain : f.token.purpose = .input ∨ f.token.purpose = .delivery ∨ f.token.purpose = .drainObserver)
    (checked : commandsOK s f a.commands = true)
    (fresh : ((origins s a.presentation a.commands).all fun id => (lookup s.broker id).isNone) = true)
    (published : publishActions s (batchActions s a.presentation a.commands ++ deliveryActions f.delivery a.appCommit) = some produced)
    (owners : following.owned = s.owned ++ batchOwners s a.presentation a.commands)
    (broker : following.broker = produced.broker) (empty : following.flight = none) : SupervisorReserve following := by
  have headroom := pending_grant_headroom s f h pending domain
  have absent := checked_fresh s.broker (origins s a.presentation a.commands) fresh
  have batch := published_batch s produced _ published
  have plan := accepted_batch_plan s a.presentation a.commands f a.appCommit h.journal_plan h.registered absent checked headroom produced.broker batch
  have registered := batch_owners_registered s a.presentation a.commands (deliveryActions f.delivery a.appCommit) produced.broker batch h.registered
  apply reserve_idle following
  · simpa only [owners,broker] using plan
  · simpa only [owners,broker] using registered
  · exact empty

theorem reserve_after_run (s next : State) (h : SupervisorReserve s) (actions : List Action)
    (admitted : ∀ a ∈ actions, GrantAdmission s.owned a)
    (owners : next.owned = s.owned) (broker : next.broker = LakeportSession.run s.broker actions)
    (flight : next.flight = s.flight) : SupervisorReserve next := by
  have plan := resource_plan_run s.owned s.broker actions h.journal_plan admitted
  have registered : ownerIds s.owned ⊆ tableIds (LakeportSession.run s.broker actions) := by
    intro id member
    exact table_run_monotone s.broker actions (h.registered member)
  have budget : next.broker.budget = s.broker.budget := by rw [broker]; exact broker_run_budget s.broker actions
  exact {
    journal_plan := by simpa only [owners,broker] using plan
    registered := by simpa only [owners,broker] using registered
    flight_reservation := by
      intro f pending
      exact h.flight_reservation f (flight.symm.trans pending)
    pending_bound := by simpa only [PendingBound,reserved,pendingReservation,owners,flight,budget] using h.pending_bound }

theorem reserve_after_run_idle (s next : State) (h : SupervisorReserve s) (actions : List Action)
    (admitted : ∀ a ∈ actions, GrantAdmission s.owned a)
    (owners : next.owned = s.owned) (broker : next.broker = LakeportSession.run s.broker actions)
    (empty : next.flight = none) : SupervisorReserve next := by
  apply reserve_idle next
  · simpa only [owners,broker] using resource_plan_run s.owned s.broker actions h.journal_plan admitted
  · intro id member
    rw [owners] at member
    rw [broker]
    exact table_run_monotone s.broker actions (h.registered member)
  · exact empty

theorem reserve_control_flight (s next : State) (h : SupervisorReserve s) (f : Flight)
    (owners : next.owned = s.owned) (broker : next.broker = s.broker) (flight : next.flight = some f)
    (zero : f.reservation = ⟨0,0,0⟩) (control : callReservation f.token.purpose f.grant = ⟨0,0,0⟩) : SupervisorReserve next := by
  apply reserve_zero_pending next
  · simpa only [owners,broker] using h.journal_plan
  · simpa only [owners,broker] using h.registered
  · intro current pending
    have same := Option.some.inj (flight.symm.trans pending)
    subst current
    exact zero.trans control.symm
  · simp [pendingReservation,flight,zero]

theorem reserve_invalidate (next : State) (h : SupervisorReserve next) : SupervisorReserve (invalidateCut next) := by
  unfold invalidateCut
  split
  · exact h
  · exact reserve_frame next _ h rfl rfl rfl

theorem reserve_delivery_map (next : State) (id : OriginId) (h : SupervisorReserve next) :
    SupervisorReserve {next with flight := next.flight.map fun f => {f with delivery := some id}} := by
  have loan : pendingReservation {next with flight := next.flight.map fun f => {f with delivery := some id}} = pendingReservation next := by
    unfold pendingReservation
    cases next.flight <;> rfl
  have sameReserve : reserved {next with flight := next.flight.map fun f => {f with delivery := some id}} = reserved next := rfl
  exact {
    journal_plan := h.journal_plan
    registered := h.registered
    flight_reservation := by
      intro f pending
      cases old : next.flight with
      | none => simp [old] at pending
      | some previous =>
        simp [old] at pending
        subst f
        exact h.flight_reservation previous old
    pending_bound := by simpa only [PendingBound,loan,sameReserve] using h.pending_bound }

theorem reserve_filtered (s next : State) (predicate : Flight → Bool) (h : SupervisorReserve s)
    (owners : next.owned = s.owned) (broker : next.broker = s.broker)
    (flight : next.flight = s.flight.filter predicate) : SupervisorReserve next := by
  cases old : s.flight with
  | none =>
    apply reserve_idle next
    · simpa only [owners,broker] using h.journal_plan
    · simpa only [owners,broker] using h.registered
    · simpa [old] using flight
  | some f =>
    by_cases kept : predicate f = true
    · apply reserve_frame s next h owners broker
      simpa [old,Option.filter,kept] using flight
    · apply reserve_idle next
      · simpa only [owners,broker] using h.journal_plan
      · simpa only [owners,broker] using h.registered
      · simpa [old,Option.filter,kept] using flight

theorem reserve_candidate_fault (s : State) (id : Nat) (h : SupervisorReserve s) : SupervisorReserve (candidateFault s id).state :=
  reserve_idle _ h.journal_plan h.registered rfl

theorem reserve_fault (s : State) (h : SupervisorReserve s) : SupervisorReserve (fault s).state := by
  let actions := withdrawalActions s.broker (s.awaiting.toList.flatMap Publication.origins)
  unfold fault
  dsimp only
  split
  · exact reserve_idle _ h.journal_plan h.registered rfl
  · rename_i produced published
    rcases published_state s produced actions published with ⟨b,accepted,rfl⟩
    exact reserve_after_run_idle s _ h actions (withdrawal_actions_granted s.owned s.broker _) rfl
      (batch_embedding s.broker actions b accepted).symm rfl

theorem reserve_accepted (s : State) (a : Accepted) (h : SupervisorReserve s) : SupervisorReserve (acceptReply s a).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_fault s h)
    | split
    | dsimp only
  all_goals
    rename_i produced published
    exact (reserve_accepted_outcome s _ a produced _ h (by assumption)
      (checked_domain_purpose _ (by assumption)) (by simp_all <;> simp [commandsOK]) (by simp_all) published rfl rfl rfl)

theorem reserve_published (s next : State) (actions : List Action) (h : SupervisorReserve s)
    (admitted : ∀ a ∈ actions, GrantAdmission s.owned a) (published : publishActions s actions = some next) : SupervisorReserve next := by
  rcases published_state s next actions published with ⟨b,accepted,rfl⟩
  exact reserve_after_run s _ h actions admitted rfl (batch_embedding s.broker actions b accepted).symm rfl

theorem completion_action_granted (s : State) (o : Owned) (id : OriginId) (p : Payload)
    (selected : s.owned.find? (fun owner => owner.origin == id) = some o)
    (bounded : payloadBytes p ≤ o.grant.maxCompletionBytes) :
    ∀ a ∈ [Action.complete id p], GrantAdmission s.owned a := by
  intro a member
  simp only [List.mem_singleton] at member
  subst a
  have same : o.origin = id := by simpa using List.find?_some selected
  exact ⟨o,List.mem_of_find?_eq_some selected,same,bounded⟩

theorem reserve_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload) (h : SupervisorReserve s) :
    SupervisorReserve (completion s id principal p).state := by
  unfold completion
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_published s _ [.markUnknown id] h (by intro action member; simp only [List.mem_singleton] at member; subst action; trivial) (by assumption))
    | (solve | exact reserve_published s _ [.complete id p] h (completion_action_granted s _ id p (by assumption) (by omega)) (by assumption))
    | split
    | dsimp only

theorem reserve_presented (s : State) (t : Token) (commit : PresentationCommitId) (count : Nat) (ready : Bool)
    (h : SupervisorReserve s) : SupervisorReserve (presentedReply s t commit count ready).state := by
  unfold presentedReply
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_fault s h)
    | split
    | dsimp only
  all_goals
    rename_i produced published
    rcases published_state s produced _ published with ⟨b,accepted,rfl⟩
    refine reserve_after_run_idle s _ h _ ?_ rfl (batch_embedding s.broker _ b accepted).symm rfl
    intro action member
    rcases List.mem_map.mp member with ⟨id,_,rfl⟩
    trivial

theorem reserve_reload (s : State) (m : Message) (h : SupervisorReserve s) : SupervisorReserve (reloadStep s m).state := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact reserve_frame s _ h rfl rfl rfl)
      | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
      | (solve | exact reserve_control_flight s _ h _ rfl rfl rfl rfl (by simp [callReservation]))
      | (solve | exact reserve_filtered s _ _ h rfl rfl rfl)
      | split
      | dsimp only
  all_goals
    rename_i produced published
    rcases published_state s produced _ published with ⟨b,accepted,rfl⟩
    exact reserve_after_run_idle s _ h _ (orphan_actions_granted s.owned s.broker _) rfl
      (batch_embedding s.broker _ b accepted).symm rfl

theorem reserve_ack (s : State) (p : Publication) (h : SupervisorReserve s) : SupervisorReserve (ack s p).state := by
  unfold ack
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_begin s _ _ _ h)
    | split
    | dsimp only

theorem reserve_request_copy (s : State) (id : OriginId) (h : SupervisorReserve s) : SupervisorReserve (requestCopy s id).state := by
  unfold requestCopy
  repeat' first | (solve | exact reserve_frame s _ h rfl rfl rfl) | split | dsimp only

theorem reserve_copied (s : State) (c : Copy) (h : SupervisorReserve s) : SupervisorReserve (copied s c).state := by
  unfold copied
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact (reserve_after_run s _ h [.commitBegin c.origin]
        (by intro action member; simp only [List.mem_singleton] at member; subst action; trivial) rfl rfl rfl))
    | split
    | dsimp only

theorem reserve_message_drainObserver (s : State) (binding : Binding) (grant : Grant) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.drainObserver binding grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_begin s _ _ _ h)
    | (solve | exact reserve_invalidate _ (reserve_begin s _ _ _ h))
    | split
    | dsimp only

theorem reserve_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.input binding bytes grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_begin s _ _ _ h)
    | (solve | exact reserve_invalidate _ (reserve_begin s _ _ _ h))
    | split
    | dsimp only

theorem reserve_message_rejected (s : State) (token : Token) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.rejected token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_reload s _ h)
    | split
    | dsimp only

theorem reserve_message_accepted (s : State) (reply : Accepted) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.accepted reply)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_accepted s _ h)
    | split
    | dsimp only

theorem reserve_message_trapped (s : State) (token : Token) (failure : CallFailure) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.trapped token failure)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_reload s _ h)
    | (solve | exact reserve_fault s h)
    | split
    | dsimp only

theorem reserve_message_presentationFailed (s : State) (publication : Publication) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.presentationFailed publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_fault s h)
    | (solve | exact reserve_begin s _ _ _ h)
    | split
    | dsimp only

theorem reserve_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.remountPrepared token generation buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_fault s h)
    | split
    | dsimp only

theorem reserve_message_hostAck (s : State) (publication : Publication) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.hostAck publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_ack s _ h)
    | split
    | dsimp only

theorem reserve_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.presented token commit count observerQueueEmpty)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_presented s _ _ _ _ h)
    | split
    | dsimp only

theorem reserve_message_requestCopy (s : State) (origin : OriginId) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.requestCopy origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_request_copy s _ h)
    | split
    | dsimp only

theorem reserve_message_copied (s : State) (copy : Copy) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.copied copy)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_copied s _ h)
    | split
    | dsimp only

theorem reserve_message_copyFailed (s : State) (token : Token) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.copyFailed token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | split
    | dsimp only

theorem reserve_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.completion binding origin principal payload)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_completion s _ _ _ h)
    | split
    | dsimp only

theorem reserve_message_requestDelivery (s : State) (origin : OriginId) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.requestDelivery origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_begin s _ _ _ h)
    | (solve | exact reserve_frame _ _ (reserve_delivery_map _ origin (reserve_begin s _ _ _ h)) rfl rfl rfl)
    | split
    | dsimp only

theorem reserve_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.delivered token origin commit)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | split
    | dsimp only

theorem reserve_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.observeHost binding idle transient)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | split
    | dsimp only

theorem reserve_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | split
    | dsimp only

theorem reserve_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.dispatchUnknown binding origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | split
    | dsimp only
  all_goals exact reserve_published s _ [.markUnknown origin] h (by intro action member; simp only [List.mem_singleton] at member; subst action; trivial) (by assumption)

theorem reserve_message_remounted (s : State) (token : Token) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.remounted token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_begin s _ _ _ h)
    | split
    | dsimp only

theorem reserve_message_typedPlan (s : State) (bytes : ByteArray) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.typedPlan bytes)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_reload s _ h)
    | split
    | dsimp only

theorem reserve_message_abortCandidate (s : State) (candidate : Nat) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.abortCandidate candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_reload s _ h)
    | split
    | dsimp only

theorem reserve_message_offer (s : State) (candidate : Candidate) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.offer candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_reload s _ h)
    | split
    | dsimp only

theorem reserve_message_loaded (s : State) (token : Token) (effects : List Command) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.loaded token effects)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_reload s _ h)
    | split
    | dsimp only

theorem reserve_message_turnEnd (s : State)  (h : SupervisorReserve s) : SupervisorReserve (prepare s (.turnEnd)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_reload s _ h)
    | split
    | dsimp only

theorem reserve_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.checkpoint token checkpoint)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_reload s _ h)
    | split
    | dsimp only

theorem reserve_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_reload s _ h)
    | split
    | dsimp only

theorem reserve_message_activate (s : State) (candidate : Nat) (buffer : Nat) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.activate candidate buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_reload s _ h)
    | split
    | dsimp only

theorem reserve_message_activationAck (s : State) (token : Token) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.activationAck token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_reload s _ h)
    | split
    | dsimp only

theorem reserve_message_revert (s : State) (candidate : Nat) (h : SupervisorReserve s) : SupervisorReserve (prepare s (.revert candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact reserve_frame s _ h rfl rfl rfl)
    | (solve | exact reserve_idle _ h.journal_plan h.registered rfl)
    | (solve | exact reserve_reload s _ h)
    | split
    | dsimp only

theorem prepare_supervisor_reserve (s : State) (m : Message) (h : SupervisorReserve s) : SupervisorReserve (prepare s m).state := by
  cases m with
  | drainObserver binding grant => exact reserve_message_drainObserver s binding grant h
  | input binding bytes grant => exact reserve_message_input s binding bytes grant h
  | rejected token => exact reserve_message_rejected s token h
  | accepted reply => exact reserve_message_accepted s reply h
  | trapped token failure => exact reserve_message_trapped s token failure h
  | presentationFailed publication => exact reserve_message_presentationFailed s publication h
  | remountPrepared token generation buffer => exact reserve_message_remountPrepared s token generation buffer h
  | hostAck publication => exact reserve_message_hostAck s publication h
  | presented token commit count observerQueueEmpty => exact reserve_message_presented s token commit count observerQueueEmpty h
  | requestCopy origin => exact reserve_message_requestCopy s origin h
  | copied copy => exact reserve_message_copied s copy h
  | copyFailed token => exact reserve_message_copyFailed s token h
  | completion binding origin principal payload => exact reserve_message_completion s binding origin principal payload h
  | requestDelivery origin => exact reserve_message_requestDelivery s origin h
  | delivered token origin commit => exact reserve_message_delivered s token origin commit h
  | observeHost binding idle transient => exact reserve_message_observeHost s binding idle transient h
  | composition binding node incarnation sequence started => exact reserve_message_composition s binding node incarnation sequence started h
  | dispatchUnknown binding origin => exact reserve_message_dispatchUnknown s binding origin h
  | remounted token => exact reserve_message_remounted s token h
  | typedPlan bytes => exact reserve_message_typedPlan s bytes h
  | abortCandidate candidate => exact reserve_message_abortCandidate s candidate h
  | offer candidate => exact reserve_message_offer s candidate h
  | loaded token effects => exact reserve_message_loaded s token effects h
  | turnEnd => exact reserve_message_turnEnd s h
  | checkpoint token checkpoint => exact reserve_message_checkpoint s token checkpoint h
  | validate token receipts dispositions rebuildCommands buffer claim => exact reserve_message_validate s token receipts dispositions rebuildCommands buffer claim h
  | activate candidate buffer => exact reserve_message_activate s candidate buffer h
  | activationAck token => exact reserve_message_activationAck s token h
  | revert candidate => exact reserve_message_revert s candidate h

theorem finalized_supervisor_reserve (s : State) (r : Result) (h : SupervisorReserve r.state) :
    SupervisorReserve (withRetirements s r).state :=
  reserve_frame r.state _ h rfl rfl rfl

theorem target_fault_supervisor_reserve (s : State) (directives : List Directive) (h : SupervisorReserve s) :
    SupervisorReserve (targetAdmissionFault s directives).state := reserve_fault s h

theorem admitted_supervisor_reserve (s : State) (m : Message) (h : SupervisorReserve s) :
    SupervisorReserve (admitProposal s (prepare s m)).state := by
  unfold admitProposal
  dsimp only
  split
  · exact finalized_supervisor_reserve s _ (prepare_supervisor_reserve s m h)
  · exact finalized_supervisor_reserve s _ (target_fault_supervisor_reserve s _ h)

theorem step_supervisor_reserve (s : State) (m : Message) (h : SupervisorReserve s) : SupervisorReserve (step s m).state := by
  unfold step
  dsimp only
  split
  · exact h
  · have consistent := admitted_journal s (prepare s m) (prepare_journal s m)
    unfold Journal at consistent
    change SupervisorReserve {(admitProposal s (prepare s m)).state with
      broker := LakeportSession.run s.broker (admitProposal s (prepare s m)).actions}
    rw [← consistent]
    exact admitted_supervisor_reserve s m h

theorem trace_supervisor_reserve (s : State) (messages : List Message) (h : SupervisorReserve s) : SupervisorReserve (trace s messages) := by
  induction messages generalizing s with
  | nil => exact h
  | cons m rest ih => exact ih _ (step_supervisor_reserve s m h)

theorem bootstrap_trace_reserve (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) (messages : List Message) :
    SupervisorReserve (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) :=
  trace_supervisor_reserve _ messages (bootstrap_supervisor_reserve binding artifact grants budget commit presentation generation ready idle policy jobsLeft)

/-- Existing origin liabilities protect the configured pending call even while
old completions or uncertainty records arrive. This is journal accounting, not
an allocator/representation-size or runtime availability claim. -/
theorem actual_usage_and_pending (s : State) (h : SupervisorReserve s) :
    recordCount s.broker + (pendingReservation s).records ≤ s.broker.budget.records ∧
    retainedPayloadBytes s.broker + (pendingReservation s).bytes ≤ s.broker.budget.retainedPayloadBytes ∧
    s.broker.table.length + (pendingReservation s).entries ≤ s.broker.budget.entries := by
  have records := record_count_bound s.broker h.journal_plan.lifecycle
  have entries := table_count_covered s.owned s.broker h.journal_plan
  have bytes := h.journal_plan.byte_credit
  unfold ByteCredit at bytes
  have reservedBound := h.pending_bound
  unfold PendingBound at reservedBound
  rw [reserved_eq] at reservedBound
  dsimp only at reservedBound
  omega

theorem bootstrap_usage_and_pending (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) (messages : List Message) :
    let current := trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages
    recordCount current.broker + (pendingReservation current).records ≤ current.broker.budget.records ∧
    retainedPayloadBytes current.broker + (pendingReservation current).bytes ≤ current.broker.budget.retainedPayloadBytes ∧
    current.broker.table.length + (pendingReservation current).entries ≤ current.broker.budget.entries :=
  actual_usage_and_pending _ (bootstrap_trace_reserve binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages)

end LakeportSession.Supervisor.Reservation
