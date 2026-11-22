import LakeportSession.Supervisor.TargetPolicy
namespace LakeportSession.Supervisor
/-- Faults deliberately mutate state and are not ordinary message rejections. -/
def Rejected (r : Result) : Prop := r.error ≠ none ∧ r.error ≠ some .appContractFault

theorem reject_exact_old (s : State) (e : Error) :
    (reject s e).state = s ∧ (reject s e).directives = [] ∧ (reject s e).actions = [] := by
  exact ⟨rfl,rfl,rfl⟩

theorem batch_embedding (b : Broker) (as : List Action) (next : Broker)
    (h : batch b as = some next) : LakeportSession.run b as = next := by
  induction as generalizing b with
  | nil => simpa [batch, LakeportSession.run] using h
  | cons a rest ih =>
    simp only [batch] at h
    split at h
    · contradiction
    · exact ih _ h

theorem batch_budget (b : Broker) (as : List Action) (next : Broker)
    (h : batch b as = some next) (hb : WithinBudget b) : WithinBudget next := by
  rw [← batch_embedding b as next h]
  exact budget_trace b as hb

theorem batch_payload_retained (b : Broker) (as : List Action) (next : Broker)
    (h : batch b as = some next) (id : OriginId) (p : Payload)
    (hp : lookup b id = some p) : lookup next id = some p := by
  rw [← batch_embedding b as next h]
  exact immutable_payload_trace b as id p hp

theorem batch_go_nodup (b : Broker) (as : List Action) (h : b.handedOut.Nodup) :
    (goIds b as).Nodup := emitted_go_ids_nodup b as h

theorem copied_missing_exact_old (s : State) (c : Copy) (h : s.copying ≠ some c) :
    (copied s c).state = s ∧ (copied s c).directives = [] := by
  simp [copied, h, reject]

theorem stale_accepted_exact_old (s : State) (a : Accepted) (h : matching s a.token = false) :
    acceptReply s a = reject s .stale := by simp [acceptReply,h]

theorem wrong_host_ack_exact_old (s : State) (p : Publication)
    (h : p.binding ≠ s.binding) : ack s p = reject s .stale := by simp [ack,h]

theorem rejected_reply_preserves_broker (s : State) (t : Token)
    (h : matching s t = true) (hp : paused s = false) : (step s (.rejected t)).state.broker = s.broker := by
  cases hr : s.reload <;> simp [step,prepare,h,hp,ok,LakeportSession.run,admitProposal,withRetirements,candidateRetirement,targetsAllowed,hr]

theorem copy_failure_no_handout (s : State) (t : Token) :
    (step s (.copyFailed t)).state.broker = s.broker := by
  cases hr : s.reload <;>
    simp only [step,prepare,admitProposal,withRetirements,candidateRetirement,hr]
  all_goals repeat' first | (solve | rfl) | split | dsimp only

theorem paused_copy_denied (s : State) (id : OriginId) (h : paused s = true) :
    requestCopy s id = reject s .busy := by simp [requestCopy,h]

theorem grant_reservation_exact (g : Grant) :
    (grantReservation g).records = g.maxCommands * 6 ∧
    (grantReservation g).bytes = g.maxCommands * (g.maxCommandBytes + g.maxCompletionBytes) := by
  exact ⟨rfl,rfl⟩
theorem step_broker_embedding (s : State) (m : Message) :
    (step s m).state.broker = LakeportSession.run s.broker (step s m).actions := by
  unfold step
  dsimp only
  split <;> rfl

theorem rejection_exact_old (s : State) (m : Message) (h : Rejected (step s m)) :
    (step s m).state = s ∧ (step s m).directives = [] ∧ (step s m).actions = [] := by
  by_cases hg : ((prepare s m).error.isSome && (prepare s m).error != some .appContractFault) = true
  · simp [step,hg]
  · have hs : Rejected (admitProposal s (prepare s m)) := by simpa only [Rejected,step,if_neg hg] using h
    rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
    · have hh : (prepare s m).error ≠ none ∧ (prepare s m).error ≠ some .appContractFault := by
        simpa only [Rejected,good.2.2.2.2.2] using hs
      have yes : ((prepare s m).error.isSome && (prepare s m).error != some .appContractFault) = true := by
        cases he : (prepare s m).error with
        | none => exact False.elim (hh.1 he)
        | some e =>
          have ne : e ≠ .appContractFault := fun eq => hh.2 (he.trans (congrArg some eq))
          simp [ne]
      exact False.elim (hg yes)
    · exact False.elim (hs.2 bad.2.2.2.2.2)

theorem step_budget (s : State) (m : Message) (h : WithinBudget s.broker) :
    WithinBudget (step s m).state.broker := by
  rw [step_broker_embedding]
  exact budget_trace s.broker _ h

theorem step_payload_retained (s : State) (m : Message) (id : OriginId) (p : Payload)
    (h : lookup s.broker id = some p) : lookup (step s m).state.broker id = some p := by
  rw [step_broker_embedding]
  exact immutable_payload_trace s.broker _ id p h

def trace (s : State) : List Message → State
  | [] => s
  | m :: rest => trace (step s m).state rest

def traceActions (s : State) : List Message → List Action
  | [] => []
  | m :: rest => (step s m).actions ++ traceActions (step s m).state rest

theorem run_append (b : Broker) (xs ys : List Action) :
    LakeportSession.run b (xs ++ ys) = LakeportSession.run (LakeportSession.run b xs) ys := by
  induction xs generalizing b with
  | nil => rfl
  | cons a xs ih => exact ih _

theorem trace_broker_embedding (s : State) (ms : List Message) :
    (trace s ms).broker = LakeportSession.run s.broker (traceActions s ms) := by
  induction ms generalizing s with
  | nil => rfl
  | cons m ms ih =>
    simp only [trace,traceActions,run_append,ih,step_broker_embedding]

theorem trace_budget (s : State) (ms : List Message) (h : WithinBudget s.broker) :
    WithinBudget (trace s ms).broker := by
  rw [trace_broker_embedding]
  exact budget_trace s.broker _ h

theorem trace_payload_retained (s : State) (ms : List Message) (id : OriginId) (p : Payload)
    (h : lookup s.broker id = some p) : lookup (trace s ms).broker id = some p := by
  rw [trace_broker_embedding]
  exact immutable_payload_trace s.broker _ id p h

theorem trace_action_go_nodup (s : State) (ms : List Message) (h : s.broker.handedOut.Nodup) :
    (goIds s.broker (traceActions s ms)).Nodup := emitted_go_ids_nodup s.broker _ h
theorem copied_go_correspondence (s : State) (c : Copy) :
    dispatchIds (copied s c).directives = goIds s.broker (copied s c).actions := by
  unfold copied
  split
  · rfl
  · cases hg : (commitBegin s.broker c.origin).go with
    | none => simp [hg,reject,dispatchIds,goIds]
    | some g => simp [ok,dispatchIds,goIds,LakeportSession.step,hg]

theorem copied_authority_requires_receipt (s : State) (c : Copy)
    (h : (copied s c).directives ≠ []) :
    s.copying = some c ∧ c.token.binding = s.binding ∧ paused s = false ∧ barredInstance s s.binding.instanceId = false := by
  unfold copied at h
  split at h
  · exact False.elim (h rfl)
  · rename_i guard
    simp only [Bool.or_eq_true, bne_iff_ne] at guard
    by_cases hc : s.copying = some c
    · by_cases hb : c.token.binding = s.binding
      · cases hp : paused s with
        | false =>
          cases hbar : barredInstance s s.binding.instanceId with
          | false => exact ⟨hc,hb,rfl,rfl⟩
          | true => exact False.elim (guard (Or.inl (Or.inl (Or.inl hbar))))
        | true => exact False.elim (guard (Or.inl (Or.inl (Or.inr hp))))
      · exact False.elim (guard (Or.inr hb))
    · exact False.elim (guard (Or.inl (Or.inr hc)))
theorem dispatchIds_append (xs ys : List Directive) :
    dispatchIds (xs ++ ys) = dispatchIds xs ++ dispatchIds ys := by
  simp [dispatchIds,List.filterMap_append]

theorem ordinary_no_go (ds : List Directive) : dispatchIds (ordinaryDirectives ds) = [] := by
  induction ds with
  | nil => rfl
  | cons d ds ih => cases d <;> simpa [ordinaryDirectives,dispatchIds] using ih

theorem journal_go_correspondence (b : Broker) (nonce : Nat) (as : List Action) :
    dispatchIds (journalDirectives b nonce as) = goIds b as := by
  induction as generalizing b with
  | nil => rfl
  | cons a rest ih =>
    simp only [journalDirectives,goIds,dispatchIds_append,ih]
    cases h : (LakeportSession.step b a).go <;> rfl

theorem step_go_correspondence (s : State) (m : Message) :
    dispatchIds (step s m).directives = goIds s.broker (step s m).actions := by
  unfold step
  dsimp only
  split
  · rfl
  · simp only [dispatchIds_append,ordinary_no_go,List.nil_append,journal_go_correspondence]

def traceDispatchIds (s : State) : List Message → List OriginId
  | [] => []
  | m :: rest => dispatchIds (step s m).directives ++ traceDispatchIds (step s m).state rest

theorem goIds_append (b : Broker) (xs ys : List Action) :
    goIds b (xs ++ ys) = goIds b xs ++ goIds (LakeportSession.run b xs) ys := by
  induction xs generalizing b with
  | nil => rfl
  | cons a xs ih => simp [goIds,LakeportSession.run,ih,List.append_assoc]

theorem trace_go_correspondence (s : State) (ms : List Message) :
    traceDispatchIds s ms = goIds s.broker (traceActions s ms) := by
  induction ms generalizing s with
  | nil => rfl
  | cons m rest ih =>
    simp only [traceDispatchIds,traceActions,goIds_append,step_go_correspondence,ih,step_broker_embedding]

theorem emitted_dispatch_go_nodup (s : State) (ms : List Message) (h : s.broker.handedOut.Nodup) :
    (traceDispatchIds s ms).Nodup := by
  rw [trace_go_correspondence]
  exact emitted_go_ids_nodup s.broker _ h
theorem fault_no_release (s : State) (id : OriginId) :
    Action.releaseRecorded id ∉ (fault s).actions := by
  unfold fault
  dsimp only
  split <;> simp

theorem presented_release_provenance (s : State) (t : Token) (commit : PresentationCommitId)
    (count : Nat) (ready : Bool) (id : OriginId)
    (h : Action.releaseRecorded id ∈ (presentedReply s t commit count ready).actions) :
    matching s t = true ∧ t.purpose = .presentationAck ∧
      ∃ a, s.awaiting = some a ∧ a.presentation = commit ∧ a.origins.length = count ∧ id ∈ a.origins := by
  unfold presentedReply at h
  split at h
  · simp [reject] at h
  · rename_i hm
    cases ha : s.awaiting with
    | none =>
      simp only [ha] at h
      unfold fault at h
      dsimp only at h
      split at h <;> simp at h
      all_goals
        rcases List.mem_filterMap.mp h with ⟨x,_,hx⟩
        split at hx <;> simp at hx
    | some a =>
      simp only [ha] at h
      split at h
      · unfold fault at h
        dsimp only at h
        split at h <;> simp at h
        all_goals
          rcases List.mem_filterMap.mp h with ⟨x,_,hx⟩
          split at hx <;> simp at hx
      · rename_i hg
        have facts : t.purpose = .presentationAck ∧ a.presentation = commit ∧ a.origins.length = count := by
          simpa only [Bool.or_eq_true,bne_iff_ne,not_or,Decidable.not_not,and_assoc] using hg
        have member : id ∈ a.origins := by
          cases hb : publishActions s (a.origins.map Action.releaseRecorded) with
          | none =>
            simp only [hb] at h
            exact False.elim (fault_no_release s id h)
          | some next => simpa [hb,ok] using h
        exact ⟨by simpa using hm,facts.1,a,rfl,facts.2.1,facts.2.2,member⟩

theorem accept_no_release (s : State) (a : Accepted) (id : OriginId) :
    Action.releaseRecorded id ∉ (acceptReply s a).actions := by
  unfold acceptReply
  repeat first
    | (solve | exact fault_no_release s id)
    | (solve | simp [reject,ok,List.mem_map])
    | split
    | dsimp only
theorem reload_no_release (s : State) (m : Message) (id : OriginId) :
    Action.releaseRecorded id ∉ (reloadStep s m).actions := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat first
      | (solve | simp [reject,ok,candidateFault,List.mem_filterMap])
      | split
      | dsimp only
  simp only [ok]
  intro h
  rcases List.mem_filterMap.mp h with ⟨d,_,hd⟩
  cases d with
  | rebind origin grant => simp at hd
  | orphan origin => split at hd <;> simp at hd
theorem prepare_release_message (s : State) (m : Message) (id : OriginId)
    (h : Action.releaseRecorded id ∈ (prepare s m).actions) :
    ∃ t c n ready, m = .presented t c n ready := by
  cases m
  case presented t c n ready => exact ⟨t,c,n,ready,rfl⟩
  all_goals simp only [prepare] at h
  all_goals
    repeat first
      | (solve | exact False.elim (fault_no_release s id h))
      | (solve | exact False.elim (accept_no_release s _ id h))
      | (solve | exact False.elim (reload_no_release s _ id h))
      | (solve | simp [reject,ok,candidateFault] at h)
      | split at h
      | dsimp only at h
  all_goals
    repeat first
      | (solve | simp [reject,ok] at h)
      | simp only [beginCall,ack,requestCopy,copied,completion] at h
      | split at h
      | dsimp only at h
theorem step_release_provenance (s : State) (m : Message) (id : OriginId)
    (h : Action.releaseRecorded id ∈ (step s m).actions) :
    ∃ t c n ready, m = .presented t c n ready ∧ matching s t = true ∧
      t.purpose = .presentationAck ∧ ∃ a, s.awaiting = some a ∧
        a.presentation = c ∧ a.origins.length = n ∧ id ∈ a.origins := by
  have hp : Action.releaseRecorded id ∈ (prepare s m).actions := by
    unfold step at h
    dsimp only at h
    split at h
    · simp at h
    · rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
      · simpa only [good.1] using h
      · exact False.elim (fault_no_release s id (by simpa only [bad.1] using h))
  rcases prepare_release_message s m id hp with ⟨t,c,n,ready,hm⟩
  subst m
  have provenance := presented_release_provenance s t c n ready id hp
  exact ⟨t,c,n,ready,rfl,provenance⟩
theorem fault_no_commit (s : State) (id : OriginId) :
    Action.commitBegin id ∉ (fault s).actions := by
  unfold fault
  dsimp only
  split <;> simp

theorem accept_no_commit (s : State) (a : Accepted) (id : OriginId) :
    Action.commitBegin id ∉ (acceptReply s a).actions := by
  unfold acceptReply
  repeat first
    | (solve | exact fault_no_commit s id)
    | (solve | simp [reject,ok,List.mem_map])
    | split
    | dsimp only
theorem reload_no_commit (s : State) (m : Message) (id : OriginId) :
    Action.commitBegin id ∉ (reloadStep s m).actions := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat first
      | (solve | simp [reject,ok,candidateFault,List.mem_filterMap])
      | split
      | dsimp only
  simp only [ok]
  intro h
  rcases List.mem_filterMap.mp h with ⟨d,_,hd⟩
  cases d with
  | rebind origin grant => simp at hd
  | orphan origin => split at hd <;> simp at hd

theorem presented_no_commit (s : State) (t : Token) (c : PresentationCommitId) (n : Nat) (ready : Bool) (id : OriginId) :
    Action.commitBegin id ∉ (presentedReply s t c n ready).actions := by
  unfold presentedReply
  repeat first
    | (solve | exact fault_no_commit s id)
    | (solve | simp [reject,ok,List.mem_map])
    | split
    | dsimp only

theorem prepare_commit_message (s : State) (m : Message) (id : OriginId)
    (h : Action.commitBegin id ∈ (prepare s m).actions) :
    ∃ c, m = .copied c := by
  cases m
  case copied c => exact ⟨c,rfl⟩
  all_goals simp only [prepare] at h
  all_goals
    repeat first
      | (solve | exact False.elim (fault_no_commit s id h))
      | (solve | exact False.elim (accept_no_commit s _ id h))
      | (solve | exact False.elim (reload_no_commit s _ id h))
      | (solve | exact False.elim (presented_no_commit s _ _ _ _ id h))
      | (solve | simp [reject,ok,candidateFault] at h)
      | split at h
      | dsimp only at h
  all_goals
    repeat first
      | (solve | simp [reject,ok] at h)
      | simp only [beginCall,ack,requestCopy,completion] at h
      | split at h
      | dsimp only at h

theorem step_commit_copy_receipt (s : State) (m : Message) (id : OriginId)
    (h : Action.commitBegin id ∈ (step s m).actions) :
    ∃ c, m = .copied c ∧ id = c.origin ∧ s.copying = some c ∧ c.token.binding = s.binding ∧ paused s = false ∧ barredInstance s s.binding.instanceId = false := by
  have hp : Action.commitBegin id ∈ (prepare s m).actions := by
    unfold step at h
    dsimp only at h
    split at h
    · simp at h
    · rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
      · simpa only [good.1] using h
      · exact False.elim (fault_no_commit s id (by simpa only [bad.1] using h))
  rcases prepare_commit_message s m id hp with ⟨c,hm⟩
  subst m
  have hc : (copied s c).directives ≠ [] := by
    simp only [prepare] at hp
    unfold copied at hp ⊢
    repeat first | (solve | simp_all [reject,ok]) | split at hp | dsimp only at hp ⊢
  have hid : id = c.origin := by
    simp only [prepare] at hp
    unfold copied at hp
    repeat first | (solve | simp_all [reject,ok]) | split at hp | dsimp only at hp
  exact ⟨c,rfl,hid,copied_authority_requires_receipt s c hc⟩

theorem broker_release_delta (b : Broker) (a : Action) (id : OriginId)
    (h : id ∈ (LakeportSession.step b a).state.released) :
    id ∈ b.released ∨ a = .releaseRecorded id := by
  cases a <;> simp only [LakeportSession.step,enroll,releaseRecorded,commitBegin,
    withdraw,markUnknown,complete,deliveredAppCommit] at h <;>
    repeat first | split at h | simp_all [LakeportSession.accept,LakeportSession.reject]
  all_goals try simp only [LakeportSession.reject] at h
  all_goals first | exact Or.inl h | exact h.imp (fun x => x) Eq.symm

theorem broker_run_release_delta (b : Broker) (as : List Action) (id : OriginId)
    (h : id ∈ (LakeportSession.run b as).released) :
    id ∈ b.released ∨ Action.releaseRecorded id ∈ as := by
  induction as generalizing b with
  | nil => exact Or.inl h
  | cons a rest ih =>
    rcases ih _ h with old | later
    · rcases broker_release_delta b a id old with old | current
      · exact Or.inl old
      · exact Or.inr (by simp [current])
    · exact Or.inr (List.mem_cons_of_mem a later)

theorem newly_released_provenance (s : State) (m : Message) (id : OriginId)
    (h : id ∈ (step s m).state.broker.released) (fresh : id ∉ s.broker.released) :
    ∃ t c n ready, m = .presented t c n ready ∧ matching s t = true ∧
      t.purpose = .presentationAck ∧ ∃ a, s.awaiting = some a ∧
        a.presentation = c ∧ a.origins.length = n ∧ id ∈ a.origins := by
  rw [step_broker_embedding] at h
  rcases broker_run_release_delta s.broker (step s m).actions id h with old | current
  · exact False.elim (fresh old)
  · exact step_release_provenance s m id current
theorem publishActions_binding (s next : State) (as : List Action)
    (h : publishActions s as = some next) : next.binding = s.binding := by
  unfold publishActions at h
  cases hb : batch s.broker as with
  | none => simp [hb] at h
  | some b => simp [hb] at h; cases h; rfl

theorem fault_binding (s : State) : (fault s).state.binding = s.binding := by
  unfold fault
  dsimp only
  split
  · rfl
  · rename_i next hp
    exact publishActions_binding s next _ hp

theorem accepted_binding (s : State) (a : Accepted) : (acceptReply s a).state.binding = s.binding := by
  unfold acceptReply
  repeat' first
    | (solve | exact fault_binding s)
    | (solve | rfl)
    | (solve | simpa only [ok] using (publishActions_binding s _ _ (by assumption)))
    | split
    | dsimp only

theorem reload_route_monotone (s : State) (m : Message) :
    s.binding.route.value ≤ (reloadStep s m).state.binding.route.value := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat first
      | (solve | simp [reject,ok,candidateFault])
      | split
      | dsimp only
  all_goals
    rename_i next hp
    have hb := publishActions_binding s next _ hp
    simpa [ok,hb]
theorem completion_binding (s : State) (id : OriginId) (principal : Nat) (p : Payload) :
    (completion s id principal p).state.binding = s.binding := by
  unfold completion
  repeat' first
    | (solve | rfl)
    | (solve | simpa only [ok] using (publishActions_binding s _ _ (by assumption)))
    | split
    | dsimp only

theorem presented_binding (s : State) (t : Token) (c : PresentationCommitId) (n : Nat) (ready : Bool) :
    (presentedReply s t c n ready).state.binding = s.binding := by
  unfold presentedReply
  repeat' first
    | (solve | rfl)
    | (solve | exact fault_binding s)
    | (solve | simpa only [ok] using (publishActions_binding s _ _ (by assumption)))
    | split
    | dsimp only

theorem prepare_route_monotone (s : State) (m : Message) :
    s.binding.route.value ≤ (prepare s m).state.binding.route.value := by
  cases m <;> simp only [prepare]
  all_goals
    repeat' first
      | (solve | exact reload_route_monotone s _)
      | (solve | simp only [accepted_binding,completion_binding,presented_binding,fault_binding]; exact Nat.le_refl _)
      | (solve | simp [reject,ok,candidateFault])
      | split
      | dsimp only
  all_goals
    try simp only [beginCall,ack,requestCopy,copied,invalidateCut]
    repeat' first
      | (solve | simp [reject,ok])
      | split
      | dsimp only
  all_goals
    have hb := publishActions_binding s _ _ (by assumption)
    simpa only [ok,hb] using Nat.le_refl s.binding.route.value

theorem step_route_monotone (s : State) (m : Message) :
    s.binding.route.value ≤ (step s m).state.binding.route.value := by
  unfold step
  dsimp only
  split
  · exact Nat.le_refl _
  · rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
    · rw [good.2.1]; exact prepare_route_monotone s m
    · rw [bad.2.1]; exact Nat.le_refl _

theorem trace_route_monotone (s : State) (ms : List Message) :
    s.binding.route.value ≤ (trace s ms).binding.route.value := by
  induction ms generalizing s with
  | nil => exact Nat.le_refl _
  | cons m rest ih => exact Nat.le_trans (step_route_monotone s m) (ih _)

theorem bootstrap_budget (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) (ms : List Message) :
    WithinBudget (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) ms).broker := by
  apply trace_budget
  exact init_within_budget budget

theorem bootstrap_go_nodup (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) (ms : List Message) :
    (traceDispatchIds (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) ms).Nodup := by
  apply emitted_dispatch_go_nodup
  exact List.nodup_nil
theorem publishActions_nonce (s next : State) (as : List Action)
    (h : publishActions s as = some next) : next.nextNonce = s.nextNonce := by
  unfold publishActions at h
  cases hb : batch s.broker as with
  | none => simp [hb] at h
  | some b => simp [hb] at h; cases h; rfl

theorem fault_nonce (s : State) : (fault s).state.nextNonce = s.nextNonce := by
  unfold fault
  dsimp only
  split
  · rfl
  · rename_i next hp
    exact publishActions_nonce s next _ hp

theorem accepted_nonce (s : State) (a : Accepted) : (acceptReply s a).state.nextNonce = s.nextNonce := by
  unfold acceptReply
  repeat' first
    | (solve | exact fault_nonce s)
    | (solve | rfl)
    | (solve | simpa only [ok] using (publishActions_nonce s _ _ (by assumption)))
    | split
    | dsimp only

theorem reload_nonce_monotone (s : State) (m : Message) :
    s.nextNonce ≤ (reloadStep s m).state.nextNonce := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat first
      | (solve | simp [reject,ok,candidateFault])
      | split
      | dsimp only
  all_goals
    rename_i next hp
    have hb := publishActions_nonce s next _ hp
    simpa [ok,hb]
theorem completion_nonce (s : State) (id : OriginId) (principal : Nat) (p : Payload) :
    (completion s id principal p).state.nextNonce = s.nextNonce := by
  unfold completion
  repeat' first
    | (solve | rfl)
    | (solve | simpa only [ok] using (publishActions_nonce s _ _ (by assumption)))
    | split
    | dsimp only

theorem presented_nonce (s : State) (t : Token) (c : PresentationCommitId) (n : Nat) (ready : Bool) :
    (presentedReply s t c n ready).state.nextNonce = s.nextNonce := by
  unfold presentedReply
  repeat' first
    | (solve | rfl)
    | (solve | exact fault_nonce s)
    | (solve | simpa only [ok] using (publishActions_nonce s _ _ (by assumption)))
    | split
    | dsimp only

theorem prepare_nonce_monotone (s : State) (m : Message) :
    s.nextNonce ≤ (prepare s m).state.nextNonce := by
  cases m <;> simp only [prepare]
  all_goals
    repeat' first
      | (solve | exact reload_nonce_monotone s _)
      | (solve | simp only [accepted_nonce,completion_nonce,presented_nonce,fault_nonce]; exact Nat.le_refl _)
      | (solve | simp [reject,ok,candidateFault])
      | split
      | dsimp only
  all_goals
    try simp only [beginCall,ack,requestCopy,copied,invalidateCut]
    repeat' first
      | (solve | simp [reject,ok])
      | split
      | dsimp only
  all_goals
    have hb := publishActions_nonce s _ _ (by assumption)
    simpa only [ok,hb] using Nat.le_refl s.nextNonce

theorem step_nonce_monotone (s : State) (m : Message) :
    s.nextNonce ≤ (step s m).state.nextNonce := by
  unfold step
  dsimp only
  split
  · exact Nat.le_refl _
  · rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
    · rw [good.2.2.1]; exact prepare_nonce_monotone s m
    · rw [bad.2.2.1]; exact Nat.le_refl _

theorem trace_nonce_monotone (s : State) (ms : List Message) :
    s.nextNonce ≤ (trace s ms).nextNonce := by
  induction ms generalizing s with
  | nil => exact Nat.le_refl _
  | cons m rest ih => exact Nat.le_trans (step_nonce_monotone s m) (ih _)


def FlightBound (s : State) : Prop := ∀ f, s.flight = some f → f.token.nonce < s.nextNonce

theorem publishActions_flight_bound (s next : State) (as : List Action)
    (hp : publishActions s as = some next) (h : FlightBound s) : FlightBound next := by
  unfold publishActions at hp
  cases hb : batch s.broker as with
  | none => simp [hb] at hp
  | some b => simp [hb] at hp; cases hp; exact h

theorem fault_flight_bound (s : State) : FlightBound (fault s).state := by
  unfold fault
  dsimp only
  split <;> simp [FlightBound]

theorem beginCall_flight_bound (s : State) (p : Purpose) (bytes : ByteArray) (g : Grant)
    (h : FlightBound s) : FlightBound (beginCall s p bytes g).state := by
  unfold beginCall
  repeat' first
    | (solve | exact h)
    | (solve | simp [reject,ok,FlightBound])
    | split
    | dsimp only

theorem accepted_flight_bound (s : State) (a : Accepted) (h : FlightBound s) :
    FlightBound (acceptReply s a).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact h)
    | (solve | exact fault_flight_bound s)
    | (solve | simp [reject,ok,FlightBound])
    | split
    | dsimp only

theorem presented_flight_bound (s : State) (t : Token) (c : PresentationCommitId) (n : Nat) (ready : Bool)
    (h : FlightBound s) : FlightBound (presentedReply s t c n ready).state := by
  unfold presentedReply
  repeat' first
    | (solve | exact h)
    | (solve | exact fault_flight_bound s)
    | (solve | simp [reject,ok,FlightBound])
    | split
    | dsimp only

theorem completion_flight_bound (s : State) (id : OriginId) (principal : Nat) (p : Payload)
    (h : FlightBound s) : FlightBound (completion s id principal p).state := by
  unfold completion
  repeat' first
    | (solve | exact h)
    | (solve | simpa only [ok] using (publishActions_flight_bound s _ _ (by assumption) h))
    | split
    | dsimp only

theorem reload_flight_bound (s : State) (m : Message) (h : FlightBound s) :
    FlightBound (reloadStep s m).state := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact h)
      | (solve | simp [reject,ok,candidateFault,FlightBound])
      | split
      | dsimp only
  all_goals try (simpa only [ok] using (publishActions_flight_bound s _ _ (by assumption) h))
  all_goals
    simp only [ok,FlightBound]
    intro f hf
    cases hs : s.flight with
    | none => simp [hs] at hf
    | some old =>
      simp [hs,Option.filter] at hf
      rcases hf with ⟨_,rfl⟩
      exact h old hs
theorem publishActions_activations (s next : State) (as : List Action)
    (h : publishActions s as = some next) : next.activations = s.activations := by
  unfold publishActions at h
  cases hb : batch s.broker as with
  | none => simp [hb] at h
  | some b => simp [hb] at h; cases h; rfl

theorem fault_activations (s : State) : (fault s).state.activations = s.activations := by
  unfold fault
  dsimp only
  split
  · rfl
  · rename_i next hp
    exact publishActions_activations s next _ hp

theorem accepted_activations (s : State) (a : Accepted) : (acceptReply s a).state.activations = s.activations := by
  unfold acceptReply
  repeat' first
    | (solve | exact fault_activations s)
    | (solve | rfl)
    | (solve | simpa only [ok] using (publishActions_activations s _ _ (by assumption)))
    | split
    | dsimp only

theorem completion_activations (s : State) (id : OriginId) (principal : Nat) (p : Payload) :
    (completion s id principal p).state.activations = s.activations := by
  unfold completion
  repeat' first
    | (solve | rfl)
    | (solve | simpa only [ok] using (publishActions_activations s _ _ (by assumption)))
    | split
    | dsimp only

theorem presented_activations (s : State) (t : Token) (c : PresentationCommitId) (n : Nat) (ready : Bool) :
    (presentedReply s t c n ready).state.activations = s.activations := by
  unfold presentedReply
  repeat' first
    | (solve | rfl)
    | (solve | exact fault_activations s)
    | (solve | simpa only [ok] using (publishActions_activations s _ _ (by assumption)))
    | split
    | dsimp only


theorem reload_activation_nodup (s : State) (m : Message) (h : s.activations.Nodup) :
    (reloadStep s m).state.activations.Nodup := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact h)
      | (solve | simp_all [reject,ok,candidateFault,List.nodup_append])
      | split
      | dsimp only
  all_goals try (have frame := publishActions_activations s _ _ (by assumption); simpa only [ok,frame] using h)
  all_goals
    simp only [ok,List.nodup_append]
    refine ⟨h,by simp,?_⟩
    intro a ha b hb hab
    simp only [List.mem_singleton] at hb
    subst b
    subst a
    simp_all

theorem prepare_activation_nodup (s : State) (m : Message) (h : s.activations.Nodup) :
    (prepare s m).state.activations.Nodup := by
  cases m <;> simp only [prepare]
  all_goals
    repeat' first
      | (solve | exact reload_activation_nodup s _ h)
      | (solve | simpa only [accepted_activations,completion_activations,presented_activations,fault_activations] using h)
      | (solve | simp [reject,ok,candidateFault]; exact h)
      | split
      | dsimp only
  all_goals
    try simp only [beginCall,ack,requestCopy,copied,invalidateCut]
    repeat' first
      | (solve | simp [reject,ok]; exact h)
      | split
      | dsimp only
  all_goals
    have frame := publishActions_activations s _ _ (by assumption)
    simpa only [ok,frame] using h

theorem step_activation_nodup (s : State) (m : Message) (h : s.activations.Nodup) :
    (step s m).state.activations.Nodup := by
  unfold step
  dsimp only
  split
  · exact h
  · rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
    · rw [good.2.2.2.2.1]; exact prepare_activation_nodup s m h
    · rw [bad.2.2.2.2.1]; exact h

theorem trace_activation_nodup (s : State) (ms : List Message) (h : s.activations.Nodup) :
    (trace s ms).activations.Nodup := by
  induction ms generalizing s with
  | nil => exact h
  | cons m rest ih => exact ih _ (step_activation_nodup s m h)

set_option maxHeartbeats 800000 in
theorem prepare_flight_bound (s : State) (m : Message) (h : FlightBound s) :
    FlightBound (prepare s m).state := by
  cases m <;> simp only [prepare]
  all_goals
    repeat' first
      | (solve | exact reload_flight_bound s _ h)
      | (solve | exact accepted_flight_bound s _ h)
      | (solve | exact presented_flight_bound s _ _ _ _ h)
      | (solve | exact completion_flight_bound s _ _ _ h)
      | (solve | exact fault_flight_bound s)
      | (solve | exact h)
      | (solve | simp [reject,ok,candidateFault,FlightBound])
      | split
      | dsimp only
  all_goals
    try simp only [beginCall,ack,requestCopy,copied,invalidateCut]
    repeat' first
      | (solve | exact h)
      | (solve | simp [reject,ok,FlightBound])
      | split
      | dsimp only
  all_goals try
    change ∀ f, s.flight = some f → f.token.nonce < s.nextNonce + 1
    intro f hf
    exact Nat.lt.step (h f hf)
  all_goals try
    simp only [FlightBound,ok,reject]
    intro f hf
    cases hs : s.flight with
    | none => simp [hs] at hf
    | some old =>
      simp [hs] at hf
      subst f
      exact h old hs
  all_goals simpa only [ok] using (publishActions_flight_bound s _ _ (by assumption) h)

theorem step_flight_bound (s : State) (m : Message) (h : FlightBound s) :
    FlightBound (step s m).state := by
  unfold step
  dsimp only
  split
  · exact h
  · rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
    · simpa only [FlightBound,good.2.2.2.1,good.2.2.1] using prepare_flight_bound s m h
    · simp only [FlightBound,bad.2.2.2.1]
      intro f impossible
      cases impossible

theorem trace_flight_bound (s : State) (ms : List Message) (h : FlightBound s) :
    FlightBound (trace s ms) := by
  induction ms generalizing s with
  | nil => exact h
  | cons m rest ih => exact ih _ (step_flight_bound s m h)
end LakeportSession.Supervisor









