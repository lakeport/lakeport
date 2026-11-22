import LakeportSession.Supervisor.Proofs
namespace LakeportSession.Supervisor.Calls
set_option autoImplicit false

/-- A pending token is retained, or minted from the previous nonce frontier.
Activation's patch-response flight is included; this does not assert it is a call. -/
def Progress (old next : State) : Prop :=
  ∀ f, next.flight = some f →
    (∃ previous, old.flight = some previous ∧ f.token = previous.token) ∨
    (f.token.nonce = old.nextNonce ∧ next.nextNonce = old.nextNonce + 1)

theorem preserved (s next : State) (h : next.flight = s.flight) : Progress s next := by
  intro f hf
  exact Or.inl ⟨f,h.symm.trans hf,rfl⟩

theorem no_flight (s next : State) (h : next.flight = none) : Progress s next := by
  intro f hf
  rw [h] at hf
  cases hf

theorem minted (s next : State) (f : Flight) (hf : next.flight = some f)
    (hn : f.token.nonce = s.nextNonce) (hc : next.nextNonce = s.nextNonce + 1) : Progress s next := by
  intro current hcurrent
  have same : f = current := Option.some.inj (hf.symm.trans hcurrent)
  subst current
  exact Or.inr ⟨hn,hc⟩

theorem transport (s source target : State) (h : Progress s source)
    (hf : target.flight = source.flight) (hn : target.nextNonce = source.nextNonce) : Progress s target := by
  intro f htarget
  rcases h f (hf.symm.trans htarget) with same | fresh
  · exact Or.inl same
  · exact Or.inr ⟨fresh.1,hn.trans fresh.2⟩

theorem filtered (s next : State) (p : Flight → Bool)
    (h : next.flight = s.flight.filter p) : Progress s next := by
  intro f hf
  rw [h] at hf
  cases hs : s.flight with
  | none => simp [hs] at hf
  | some old =>
    simp [hs,Option.filter] at hf
    rcases hf with ⟨_,rfl⟩
    exact Or.inl ⟨old,rfl,rfl⟩

theorem mapped_delivery (s next : State) (id : OriginId) (h : Progress s next) :
    Progress s {next with flight := next.flight.map (fun f => {f with delivery := some id})} := by
  intro f hf
  cases hs : next.flight with
  | none => simp [hs] at hf
  | some old =>
    simp [hs] at hf
    subst f
    exact h old hs

theorem published_fields (s next : State) (as : List Action)
    (h : publishActions s as = some next) : next.flight = s.flight ∧ next.nextNonce = s.nextNonce := by
  unfold publishActions at h
  cases hb : batch s.broker as with
  | none => simp [hb] at h
  | some b => simp [hb] at h; cases h; exact ⟨rfl,rfl⟩

theorem begin_progress (s : State) (p : Purpose) (bytes : ByteArray) (g : Grant) :
    Progress s (beginCall s p bytes g).state := by
  unfold beginCall
  repeat' first
    | (solve | exact preserved s _ rfl)
    | (solve | exact minted s _ _ rfl rfl rfl)
    | split
    | dsimp only

theorem fault_progress (s : State) : Progress s (fault s).state := by
  unfold fault
  dsimp only
  split <;> exact no_flight s _ rfl

theorem accepted_progress (s : State) (a : Accepted) : Progress s (acceptReply s a).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact preserved s _ rfl)
    | (solve | exact no_flight s _ rfl)
    | (solve | exact fault_progress s)
    | split
    | dsimp only

theorem presented_progress (s : State) (t : Token) (c : PresentationCommitId) (n : Nat) (ready : Bool) :
    Progress s (presentedReply s t c n ready).state := by
  unfold presentedReply
  repeat' first
    | (solve | exact preserved s _ rfl)
    | (solve | exact no_flight s _ rfl)
    | (solve | exact fault_progress s)
    | split
    | dsimp only

theorem completion_progress (s : State) (id : OriginId) (principal : Nat) (p : Payload) :
    Progress s (completion s id principal p).state := by
  unfold completion
  repeat' first
    | (solve | exact preserved s _ rfl)
    | split
    | dsimp only
  all_goals apply preserved s _
  all_goals simpa only [ok] using (published_fields s _ _ (by assumption)).1

theorem ack_progress (s : State) (p : Publication) : Progress s (ack s p).state := by
  unfold ack
  repeat' first
    | (solve | exact preserved s _ rfl)
    | (solve | exact begin_progress s _ _ _)
    | split
    | dsimp only

theorem invalidate_progress (s next : State) (h : Progress s next) : Progress s (invalidateCut next) := by
  unfold invalidateCut
  split <;> exact h

theorem reload_progress (s : State) (m : Message) : Progress s (reloadStep s m).state := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact preserved s _ rfl)
      | (solve | exact no_flight s _ rfl)
      | (solve | exact minted s _ _ rfl rfl rfl)
      | (solve | exact filtered s _ _ rfl)
      | split
      | dsimp only
theorem request_copy_progress (s : State) (id : OriginId) : Progress s (requestCopy s id).state := by
  unfold requestCopy
  repeat' first | (solve | exact preserved s _ rfl) | split | dsimp only

theorem copied_progress (s : State) (c : Copy) : Progress s (copied s c).state := by
  unfold copied
  repeat' first | (solve | exact preserved s _ rfl) | split | dsimp only

theorem delivery_progress (s : State) (id : OriginId) : Progress s (prepare s (.requestDelivery id)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact preserved s _ rfl)
    | (solve | exact begin_progress s _ _ _)
    | (solve | exact mapped_delivery s _ id (begin_progress s _ _ _))
    | split
    | dsimp only

theorem input_progress (s : State) (b : Binding) (bytes : ByteArray) (g : Grant) :
    Progress s (prepare s (.input b bytes g)).state := by
  simp only [prepare]
  split
  · exact preserved s _ rfl
  · split
    · exact preserved s _ rfl
    · try dsimp only
      split
      · exact begin_progress s .input bytes g
      · exact invalidate_progress s _ (begin_progress s .input bytes g)

theorem drain_progress (s : State) (b : Binding) (g : Grant) :
    Progress s (prepare s (.drainObserver b g)).state := by
  simp only [prepare]
  split
  · exact preserved s _ rfl
  · split
    · exact preserved s _ rfl
    · try dsimp only
      split
      · exact begin_progress s .drainObserver ByteArray.empty g
      · exact invalidate_progress s _ (begin_progress s .drainObserver ByteArray.empty g)

theorem rejected_progress (s : State) (t : Token) : Progress s (prepare s (.rejected t)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact preserved s _ rfl)
    | (solve | exact no_flight s _ rfl)
    | (solve | exact reload_progress s (.revert _))
    | split
    | dsimp only

theorem trapped_progress (s : State) (t : Token) (reason : CallFailure) :
    Progress s (prepare s (.trapped t reason)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact preserved s _ rfl)
    | (solve | exact no_flight s _ rfl)
    | (solve | exact fault_progress s)
    | (solve | exact reload_progress s (.revert _))
    | split
    | dsimp only

theorem failed_presentation_progress (s : State) (p : Publication) :
    Progress s (prepare s (.presentationFailed p)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact preserved s _ rfl)
    | (solve | exact fault_progress s)
    | (solve | exact begin_progress s .remount ByteArray.empty _)
    | split
    | dsimp only

theorem remount_prepared_progress (s : State) (t : Token) (generation buffer : Nat) :
    Progress s (prepare s (.remountPrepared t generation buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact preserved s _ rfl)
    | (solve | exact no_flight s _ rfl)
    | (solve | exact fault_progress s)
    | split
    | dsimp only

theorem remounted_progress (s : State) (t : Token) : Progress s (prepare s (.remounted t)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact preserved s _ rfl)
    | (solve | exact begin_progress s .presentationAck ByteArray.empty _)
    | split
    | dsimp only

theorem unknown_progress (s : State) (b : Binding) (id : OriginId) :
    Progress s (prepare s (.dispatchUnknown b id)).state := by
  simp only [prepare]
  repeat' first | (solve | exact preserved s _ rfl) | split | dsimp only
  apply preserved s _
  exact (published_fields s _ _ (by assumption)).1

theorem composition_progress (s : State) (b : Binding) (node incarnation sequence : Nat) (started : Bool) :
    Progress s (prepare s (.composition b node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first | (solve | exact preserved s _ rfl) | split | dsimp only

theorem prepare_progress (s : State) (m : Message) : Progress s (prepare s m).state := by
  cases m with
  | input b bytes g => exact input_progress s b bytes g
  | drainObserver b g => exact drain_progress s b g
  | rejected t => exact rejected_progress s t
  | accepted a => exact accepted_progress s a
  | trapped t reason => exact trapped_progress s t reason
  | presentationFailed p => exact failed_presentation_progress s p
  | remountPrepared t generation buffer => exact remount_prepared_progress s t generation buffer
  | hostAck p => exact ack_progress s p
  | presented t c n ready => exact presented_progress s t c n ready
  | requestCopy id => exact request_copy_progress s id
  | copied c => exact copied_progress s c
  | copyFailed t =>
    simp only [prepare]
    split <;> exact preserved s _ rfl
  | completion b id principal p =>
    simp only [prepare]
    split
    · exact preserved s _ rfl
    · exact completion_progress s id principal p
  | requestDelivery id => exact delivery_progress s id
  | delivered t id c => exact preserved s _ rfl
  | observeHost b idle transient =>
    simp only [prepare]
    split <;> exact preserved s _ rfl
  | composition b node incarnation sequence started => exact composition_progress s b node incarnation sequence started
  | dispatchUnknown b id => exact unknown_progress s b id
  | remounted t => exact remounted_progress s t
  | typedPlan bytes => exact reload_progress s (.typedPlan bytes)
  | abortCandidate id => exact reload_progress s (.abortCandidate id)
  | offer c => exact reload_progress s (.offer c)
  | loaded t effects => exact reload_progress s (.loaded t effects)
  | turnEnd => exact reload_progress s .turnEnd
  | checkpoint t cp => exact reload_progress s (.checkpoint t cp)
  | validate t rs ds commands buffer claim => exact reload_progress s (.validate t rs ds commands buffer claim)
  | activate id buffer => exact reload_progress s (.activate id buffer)
  | activationAck t => exact reload_progress s (.activationAck t)
  | revert id => exact reload_progress s (.revert id)

/-- Actual exported transition, including complete target-admission fault selection. -/
theorem step_progress (s : State) (m : Message) : Progress s (step s m).state := by
  unfold step
  dsimp only
  split
  · exact preserved s _ rfl
  · rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
    · exact transport s _ _ (prepare_progress s m) good.2.2.2.1 good.2.2.1
    · exact no_flight s _ bad.2.2.2.1
/-- Extract genuinely emitted app calls, excluding patch correlation references. -/
def emittedCalls (ds : List Directive) : List Token :=
  ds.filterMap fun d => match d with
    | .call t => some t
    | .patch _ _ _ _ _ | .copyPayload _ | .dispatchGo _ _ | .remount _ _ |
      .targetRefused _ | .unknownOutcome _ | .retire _ | .quarantine _ => none

def Shape (old : State) (r : Result) : Prop :=
  emittedCalls r.directives = [] ∨
    ∃ t f, emittedCalls r.directives = [t] ∧ r.state.flight = some f ∧
      f.token = t ∧ t.nonce = old.nextNonce ∧ r.state.nextNonce = old.nextNonce + 1

theorem empty_shape (s : State) (r : Result) (h : emittedCalls r.directives = []) : Shape s r := Or.inl h

theorem single_shape (s : State) (r : Result) (t : Token) (f : Flight)
    (hc : emittedCalls r.directives = [t]) (hf : r.state.flight = some f)
    (ht : f.token = t) (hn : t.nonce = s.nextNonce) (hfront : r.state.nextNonce = s.nextNonce + 1) : Shape s r :=
  Or.inr ⟨t,f,hc,hf,ht,hn,hfront⟩

theorem shape_transport (s : State) (source target : Result) (h : Shape s source)
    (hc : emittedCalls target.directives = emittedCalls source.directives)
    (hf : target.state.flight = source.state.flight) (hn : target.state.nextNonce = source.state.nextNonce) : Shape s target := by
  rcases h with empty | ⟨t,f,one,pending,token,nonce,front⟩
  · exact Or.inl (hc.trans empty)
  · exact Or.inr ⟨t,f,hc.trans one,hf.trans pending,token,nonce,hn.trans front⟩

theorem calls_append (xs ys : List Directive) : emittedCalls (xs ++ ys) = emittedCalls xs ++ emittedCalls ys := by
  simp [emittedCalls,List.filterMap_append]

theorem begin_shape (s : State) (p : Purpose) (bytes : ByteArray) (g : Grant) : Shape s (beginCall s p bytes g) := by
  unfold beginCall
  repeat' first
    | (solve | exact empty_shape s _ rfl)
    | (solve | exact single_shape s _ _ _ rfl rfl rfl rfl rfl)
    | split
    | dsimp only

theorem fault_no_calls (s : State) : emittedCalls (fault s).directives = [] := by
  unfold fault
  dsimp only
  split <;> rfl

theorem accepted_no_calls (s : State) (a : Accepted) : emittedCalls (acceptReply s a).directives = [] := by
  unfold acceptReply
  repeat' first | (solve | rfl) | (solve | exact fault_no_calls s) | split | dsimp only

theorem presented_no_calls (s : State) (t : Token) (c : PresentationCommitId) (n : Nat) (ready : Bool) :
    emittedCalls (presentedReply s t c n ready).directives = [] := by
  unfold presentedReply
  repeat' first | (solve | rfl) | (solve | exact fault_no_calls s) | split | dsimp only

theorem completion_no_calls (s : State) (id : OriginId) (principal : Nat) (p : Payload) :
    emittedCalls (completion s id principal p).directives = [] := by
  unfold completion
  repeat' first | (solve | rfl) | split | dsimp only

theorem copy_request_no_calls (s : State) (id : OriginId) : emittedCalls (requestCopy s id).directives = [] := by
  unfold requestCopy
  repeat' first | (solve | rfl) | split | dsimp only

theorem copied_no_calls (s : State) (c : Copy) : emittedCalls (copied s c).directives = [] := by
  unfold copied
  repeat' first | (solve | rfl) | split | dsimp only

theorem ack_shape (s : State) (p : Publication) : Shape s (ack s p) := by
  unfold ack
  repeat' first
    | (solve | exact empty_shape s _ rfl)
    | (solve | exact begin_shape s .presentationAck ByteArray.empty _)
    | split
    | dsimp only

theorem reload_shape (s : State) (m : Message) : Shape s (reloadStep s m) := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact empty_shape s _ rfl)
      | (solve | exact single_shape s _ _ _ rfl rfl rfl rfl rfl)
      | split
      | dsimp only

theorem revert_no_calls (s : State) (id : Nat) : emittedCalls (reloadStep s (.revert id)).directives = [] := by
  simp only [reloadStep]
  repeat' first | (solve | rfl) | split | dsimp only

theorem invalidate_shape (s : State) (r : Result) (h : Shape s r) :
    Shape s {r with state := invalidateCut r.state} := by
  unfold invalidateCut
  split <;> exact h

theorem delivery_shape_map (s : State) (r : Result) (id : OriginId) (h : Shape s r) :
    Shape s {r with state := {r.state with flight := r.state.flight.map (fun f => {f with delivery := some id}), reload := none, phase := .serving}} := by
  rcases h with empty | ⟨t,f,one,pending,token,nonce,front⟩
  · exact Or.inl empty
  · refine Or.inr ⟨t,{f with delivery := some id},one,?_,token,nonce,front⟩
    simp only [pending,Option.map_some]
theorem input_shape (s : State) (b : Binding) (bytes : ByteArray) (g : Grant) : Shape s (prepare s (.input b bytes g)) := by
  simp only [prepare]
  split
  · exact empty_shape s _ rfl
  · split
    · exact empty_shape s _ rfl
    · split
      · exact begin_shape s .input bytes g
      · exact invalidate_shape s _ (begin_shape s .input bytes g)

theorem drain_shape (s : State) (b : Binding) (g : Grant) : Shape s (prepare s (.drainObserver b g)) := by
  simp only [prepare]
  split
  · exact empty_shape s _ rfl
  · split
    · exact empty_shape s _ rfl
    · split
      · exact begin_shape s .drainObserver ByteArray.empty g
      · exact invalidate_shape s _ (begin_shape s .drainObserver ByteArray.empty g)

theorem delivery_shape (s : State) (id : OriginId) : Shape s (prepare s (.requestDelivery id)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact empty_shape s _ rfl)
    | (solve | exact begin_shape s .delivery _ _)
    | (solve | exact delivery_shape_map s (beginCall s .delivery _ _) id (begin_shape s .delivery _ _))
    | split
    | dsimp only

theorem rejected_no_calls (s : State) (t : Token) : emittedCalls (prepare s (.rejected t)).directives = [] := by
  simp only [prepare]
  repeat' first | (solve | rfl) | (solve | exact revert_no_calls s _) | split | dsimp only

theorem trapped_no_calls (s : State) (t : Token) (reason : CallFailure) :
    emittedCalls (prepare s (.trapped t reason)).directives = [] := by
  simp only [prepare]
  repeat' first
    | (solve | rfl)
    | (solve | exact fault_no_calls s)
    | (solve | exact revert_no_calls s _)
    | (solve | rw [calls_append,revert_no_calls]; rfl)
    | split
    | dsimp only

theorem failed_presentation_shape (s : State) (p : Publication) : Shape s (prepare s (.presentationFailed p)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact empty_shape s _ rfl)
    | (solve | exact empty_shape s _ (fault_no_calls s))
    | (solve | exact begin_shape s .remount ByteArray.empty _)
    | split
    | dsimp only

theorem remount_prepared_no_calls (s : State) (t : Token) (generation buffer : Nat) :
    emittedCalls (prepare s (.remountPrepared t generation buffer)).directives = [] := by
  simp only [prepare]
  repeat' first | (solve | rfl) | (solve | exact fault_no_calls s) | split | dsimp only

theorem remounted_shape (s : State) (t : Token) : Shape s (prepare s (.remounted t)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact empty_shape s _ rfl)
    | (solve | exact begin_shape s .presentationAck ByteArray.empty _)
    | split
    | dsimp only

theorem unknown_no_calls (s : State) (b : Binding) (id : OriginId) :
    emittedCalls (prepare s (.dispatchUnknown b id)).directives = [] := by
  simp only [prepare]
  repeat' first | (solve | rfl) | split | dsimp only

theorem composition_no_calls (s : State) (b : Binding) (node incarnation sequence : Nat) (started : Bool) :
    emittedCalls (prepare s (.composition b node incarnation sequence started)).directives = [] := by
  simp only [prepare]
  repeat' first | (solve | rfl) | split | dsimp only

theorem prepare_shape (s : State) (m : Message) : Shape s (prepare s m) := by
  cases m with
  | input b bytes g => exact input_shape s b bytes g
  | drainObserver b g => exact drain_shape s b g
  | rejected t => exact empty_shape s _ (rejected_no_calls s t)
  | accepted a => exact empty_shape s _ (accepted_no_calls s a)
  | trapped t reason => exact empty_shape s _ (trapped_no_calls s t reason)
  | presentationFailed p => exact failed_presentation_shape s p
  | remountPrepared t generation buffer => exact empty_shape s _ (remount_prepared_no_calls s t generation buffer)
  | hostAck p => exact ack_shape s p
  | presented t c n ready => exact empty_shape s _ (presented_no_calls s t c n ready)
  | requestCopy id => exact empty_shape s _ (copy_request_no_calls s id)
  | copied c => exact empty_shape s _ (copied_no_calls s c)
  | copyFailed t =>
    simp only [prepare]
    split <;> exact empty_shape s _ rfl
  | completion b id principal p =>
    simp only [prepare]
    split
    · exact empty_shape s _ rfl
    · exact empty_shape s _ (completion_no_calls s id principal p)
  | requestDelivery id => exact delivery_shape s id
  | delivered t id c => exact empty_shape s _ rfl
  | observeHost b idle transient =>
    simp only [prepare]
    split <;> exact empty_shape s _ rfl
  | composition b node incarnation sequence started => exact empty_shape s _ (composition_no_calls s b node incarnation sequence started)
  | dispatchUnknown b id => exact empty_shape s _ (unknown_no_calls s b id)
  | remounted t => exact remounted_shape s t
  | typedPlan bytes => exact reload_shape s (.typedPlan bytes)
  | abortCandidate id => exact reload_shape s (.abortCandidate id)
  | offer c => exact reload_shape s (.offer c)
  | loaded t effects => exact reload_shape s (.loaded t effects)
  | turnEnd => exact reload_shape s .turnEnd
  | checkpoint t cp => exact reload_shape s (.checkpoint t cp)
  | validate t rs ds commands buffer claim => exact reload_shape s (.validate t rs ds commands buffer claim)
  | activate id buffer => exact reload_shape s (.activate id buffer)
  | activationAck t => exact reload_shape s (.activationAck t)
  | revert id => exact reload_shape s (.revert id)

theorem retirement_no_calls (old next : State) : emittedCalls (candidateRetirement old next) = [] := by
  unfold candidateRetirement
  split
  · rfl
  · split <;> rfl

theorem finalized_calls (s : State) (r : Result) : emittedCalls (withRetirements s r).directives = emittedCalls r.directives := by
  unfold withRetirements
  dsimp only
  rw [calls_append,retirement_no_calls,List.append_nil]

theorem denial_no_calls (bs : List Binding) :
    emittedCalls (bs.flatMap fun b => [.quarantine b.instanceId,.targetRefused b.instanceId]) = [] := by
  induction bs with
  | nil => rfl
  | cons b rest ih => simpa [emittedCalls] using ih

theorem target_fault_no_calls (s : State) (ds : List Directive) : emittedCalls (targetAdmissionFault s ds).directives = [] := by
  unfold targetAdmissionFault
  dsimp only
  rw [calls_append,fault_no_calls,denial_no_calls]
  rfl

theorem admitted_shape (s : State) (r : Result) (h : Shape s r) : Shape s (admitProposal s r) := by
  unfold admitProposal
  dsimp only
  split
  · exact shape_transport s r _ h (finalized_calls s r) rfl rfl
  · apply empty_shape s _
    rw [finalized_calls,target_fault_no_calls]

theorem ordinary_calls (ds : List Directive) : emittedCalls (ordinaryDirectives ds) = emittedCalls ds := by
  induction ds with
  | nil => rfl
  | cons d rest ih =>
    unfold emittedCalls at ih ⊢
    cases d <;> simp only [ordinaryDirectives,List.filterMap_cons] <;> rw [ih]

theorem journal_no_calls (b : Broker) (nonce : Nat) (as : List Action) : emittedCalls (journalDirectives b nonce as) = [] := by
  induction as generalizing b with
  | nil => rfl
  | cons a rest ih =>
    simp only [journalDirectives,calls_append,ih]
    cases hg : (LakeportSession.step b a).go <;> rfl

/-- Every genuinely emitted call is a singleton, identifies the stored Flight,
and consumes precisely the pre-state frontier. No claim counts patch references. -/
theorem step_shape (s : State) (m : Message) : Shape s (step s m) := by
  unfold step
  dsimp only
  split
  · exact empty_shape s _ rfl
  · apply shape_transport s (admitProposal s (prepare s m)) _ (admitted_shape s _ (prepare_shape s m))
    · simp only [calls_append,ordinary_calls,journal_no_calls,List.append_nil]
    · rfl
    · rfl
/-- Only actual app-call emissions; retained patch tokens are correlation references. -/
def callNonces (r : Result) : List Nat := (emittedCalls r.directives).map Token.nonce

def traceCallNonces (s : State) : List Message → List Nat
  | [] => []
  | m :: rest => callNonces (step s m) ++ traceCallNonces (step s m).state rest

theorem step_call_binding (s : State) (m : Message) (t : Token)
    (ht : t ∈ emittedCalls (step s m).directives) :
    ∃ f, (step s m).state.flight = some f ∧ f.token = t ∧
      t.nonce = s.nextNonce ∧ (step s m).state.nextNonce = s.nextNonce + 1 := by
  rcases step_shape s m with h | ⟨u,f,he,hf,htoken,hn,hnext⟩
  · simp [h] at ht
  · rw [he,List.mem_singleton] at ht
    subst u
    exact ⟨f,hf,htoken,hn,hnext⟩

theorem step_nonce_shape (s : State) (m : Message) :
    callNonces (step s m) = [] ∨
      callNonces (step s m) = [s.nextNonce] ∧
        (step s m).state.nextNonce = s.nextNonce + 1 := by
  rcases step_shape s m with h | ⟨t,f,he,hf,ht,hn,hnext⟩
  · exact Or.inl (by simp [callNonces,h])
  · exact Or.inr ⟨by simp [callNonces,he,hn],hnext⟩

theorem trace_call_lower_bound (s : State) (ms : List Message) :
    ∀ n ∈ traceCallNonces s ms, s.nextNonce ≤ n := by
  induction ms generalizing s with
  | nil => simp [traceCallNonces]
  | cons m rest ih =>
    intro n hn
    change n ∈ callNonces (step s m) ++ traceCallNonces (step s m).state rest at hn
    rcases List.mem_append.mp hn with head | tail
    · rcases step_nonce_shape s m with h | ⟨h,_⟩
      · simp [h] at head
      · have he : n = s.nextNonce := by simpa [h] using head
        omega
    · exact Nat.le_trans (step_nonce_monotone s m) (ih _ n tail)

/-- Emitted app-call nonces never repeat, for arbitrary initial State and messages.
This excludes patch references and does not infer every fresh Flight is a call. -/
theorem trace_call_nonces_nodup (s : State) (ms : List Message) :
    (traceCallNonces s ms).Nodup := by
  induction ms generalizing s with
  | nil => exact List.nodup_nil
  | cons m rest ih =>
    change (callNonces (step s m) ++ traceCallNonces (step s m).state rest).Nodup
    rcases step_nonce_shape s m with h | ⟨h,hnext⟩
    · simpa [h] using ih (step s m).state
    · rw [h,List.singleton_append,List.nodup_cons]
      constructor
      · intro hn
        have lower := trace_call_lower_bound (step s m).state rest s.nextNonce hn
        rw [hnext] at lower
        omega
      · exact ih _

/-- A live app flight and a payload-copy operation cannot coexist. -/
def Exclusive (s : State) : Prop := s.flight = none ∨ s.copying = none

theorem exclusive_frame (s next : State) (h : Exclusive s)
    (hf : next.flight = s.flight) (hc : next.copying = s.copying) : Exclusive next := by
  unfold Exclusive at *
  rwa [hf,hc]

theorem exclusive_published (s next : State) (as : List Action)
    (hp : publishActions s as = some next) (h : Exclusive s) : Exclusive next := by
  unfold publishActions at hp
  cases hb : batch s.broker as with
  | none => simp [hb] at hp
  | some b => simp [hb] at hp; cases hp; exact h

theorem exclusive_fault (s : State) : Exclusive (fault s).state := by
  unfold fault
  dsimp only
  split <;> exact Or.inl rfl

theorem exclusive_begin (s : State) (p : Purpose) (bytes : ByteArray) (g : Grant)
    (h : Exclusive s) : Exclusive (beginCall s p bytes g).state := by
  unfold beginCall
  repeat' first
    | (solve | exact h)
    | (solve | apply Or.inr; change s.copying = none; cases hc : s.copying <;> simp_all)
    | split
    | dsimp only

theorem exclusive_accepted (s : State) (a : Accepted) (h : Exclusive s) : Exclusive (acceptReply s a).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact h)
    | (solve | exact Or.inl rfl)
    | (solve | exact exclusive_fault s)
    | split
    | dsimp only

theorem exclusive_presented (s : State) (t : Token) (c : PresentationCommitId) (n : Nat) (ready : Bool)
    (h : Exclusive s) : Exclusive (presentedReply s t c n ready).state := by
  unfold presentedReply
  repeat' first
    | (solve | exact h)
    | (solve | exact Or.inl rfl)
    | (solve | exact exclusive_fault s)
    | split
    | dsimp only

theorem exclusive_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload)
    (h : Exclusive s) : Exclusive (completion s id principal p).state := by
  unfold completion
  repeat' first
    | (solve | exact h)
    | (solve | exact exclusive_published s _ _ (by assumption) h)
    | split
    | dsimp only

theorem exclusive_reload (s : State) (m : Message) (h : Exclusive s) : Exclusive (reloadStep s m).state := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact h)
      | (solve | exact Or.inl rfl)
      | (solve | exact Or.inr rfl)
      | (solve | simp_all [Exclusive,ok,reject,candidateFault,idle,matching])
      | split
      | dsimp only
  all_goals try (exact exclusive_published s _ _ (by assumption) h)
  all_goals rcases h with hf | hc
  all_goals simp_all [Exclusive,ok,Option.filter,matching]

theorem exclusive_ack (s : State) (p : Publication) (h : Exclusive s) : Exclusive (ack s p).state := by
  unfold ack
  repeat' first
    | (solve | exact h)
    | (solve | exact exclusive_begin s _ _ _ h)
    | split
    | dsimp only

theorem exclusive_copy_request (s : State) (id : OriginId) (h : Exclusive s) : Exclusive (requestCopy s id).state := by
  unfold requestCopy
  repeat' first
    | (solve | exact h)
    | (solve | apply Or.inl; change s.flight = none; cases hf : s.flight <;> simp_all [idle])
    | split
    | dsimp only

theorem exclusive_copied (s : State) (c : Copy) (h : Exclusive s) : Exclusive (copied s c).state := by
  unfold copied
  repeat' first
    | (solve | exact h)
    | (solve | exact Or.inr rfl)
    | split
    | dsimp only

theorem exclusive_invalidate (s : State) (h : Exclusive s) : Exclusive (invalidateCut s) := by
  unfold invalidateCut
  split <;> exact h

theorem exclusive_delivery_map (s : State) (id : OriginId) (h : Exclusive s) :
    Exclusive {s with flight := s.flight.map fun f => {f with delivery := some id}} := by
  rcases h with hf | hc
  · exact Or.inl (by simp [hf])
  · exact Or.inr hc

theorem exclusive_message_drainObserver (s : State) (binding : Binding) (grant : Grant) (h : Exclusive s) : Exclusive (prepare s (.drainObserver binding grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) (h : Exclusive s) : Exclusive (prepare s (.input binding bytes grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_rejected (s : State) (token : Token) (h : Exclusive s) : Exclusive (prepare s (.rejected token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_accepted (s : State) (reply : Accepted) (h : Exclusive s) : Exclusive (prepare s (.accepted reply)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_trapped (s : State) (token : Token) (failure : CallFailure) (h : Exclusive s) : Exclusive (prepare s (.trapped token failure)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_presentationFailed (s : State) (publication : Publication) (h : Exclusive s) : Exclusive (prepare s (.presentationFailed publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) (h : Exclusive s) : Exclusive (prepare s (.remountPrepared token generation buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_hostAck (s : State) (publication : Publication) (h : Exclusive s) : Exclusive (prepare s (.hostAck publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) (h : Exclusive s) : Exclusive (prepare s (.presented token commit count observerQueueEmpty)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_requestCopy (s : State) (origin : OriginId) (h : Exclusive s) : Exclusive (prepare s (.requestCopy origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_copied (s : State) (copy : Copy) (h : Exclusive s) : Exclusive (prepare s (.copied copy)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_copyFailed (s : State) (token : Token) (h : Exclusive s) : Exclusive (prepare s (.copyFailed token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) (h : Exclusive s) : Exclusive (prepare s (.completion binding origin principal payload)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_requestDelivery (s : State) (origin : OriginId) (h : Exclusive s) : Exclusive (prepare s (.requestDelivery origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) (h : Exclusive s) : Exclusive (prepare s (.delivered token origin commit)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) (h : Exclusive s) : Exclusive (prepare s (.observeHost binding idle transient)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) (h : Exclusive s) : Exclusive (prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) (h : Exclusive s) : Exclusive (prepare s (.dispatchUnknown binding origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_remounted (s : State) (token : Token) (h : Exclusive s) : Exclusive (prepare s (.remounted token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_typedPlan (s : State) (bytes : ByteArray) (h : Exclusive s) : Exclusive (prepare s (.typedPlan bytes)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_abortCandidate (s : State) (candidate : Nat) (h : Exclusive s) : Exclusive (prepare s (.abortCandidate candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_offer (s : State) (candidate : Candidate) (h : Exclusive s) : Exclusive (prepare s (.offer candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_loaded (s : State) (token : Token) (effects : List Command) (h : Exclusive s) : Exclusive (prepare s (.loaded token effects)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_turnEnd (s : State)  (h : Exclusive s) : Exclusive (prepare s (.turnEnd)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) (h : Exclusive s) : Exclusive (prepare s (.checkpoint token checkpoint)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) (h : Exclusive s) : Exclusive (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_activate (s : State) (candidate : Nat) (buffer : Nat) (h : Exclusive s) : Exclusive (prepare s (.activate candidate buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_activationAck (s : State) (token : Token) (h : Exclusive s) : Exclusive (prepare s (.activationAck token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_message_revert (s : State) (candidate : Nat) (h : Exclusive s) : Exclusive (prepare s (.revert candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact exclusive_frame s _ h rfl rfl)
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact exclusive_reload s _ h)
    | (solve | exact exclusive_accepted s _ h)
    | (solve | exact exclusive_presented s _ _ _ _ h)
    | (solve | exact exclusive_completion s _ _ _ h)
    | (solve | exact exclusive_ack s _ h)
    | (solve | exact exclusive_copy_request s _ h)
    | (solve | exact exclusive_copied s _ h)
    | (solve | exact exclusive_fault s)
    | (solve | exact exclusive_begin s _ _ _ h)
    | (solve | exact exclusive_invalidate _ (exclusive_begin s _ _ _ h))
    | (solve | exact exclusive_delivery_map _ _ (exclusive_begin s _ _ _ h))
    | split
    | dsimp only
  all_goals exact exclusive_published s _ _ (by assumption) h


theorem exclusive_prepare (s : State) (m : Message) (h : Exclusive s) : Exclusive (prepare s m).state := by
  cases m with
  | drainObserver binding grant => exact exclusive_message_drainObserver s binding grant h
  | input binding bytes grant => exact exclusive_message_input s binding bytes grant h
  | rejected token => exact exclusive_message_rejected s token h
  | accepted reply => exact exclusive_message_accepted s reply h
  | trapped token failure => exact exclusive_message_trapped s token failure h
  | presentationFailed publication => exact exclusive_message_presentationFailed s publication h
  | remountPrepared token generation buffer => exact exclusive_message_remountPrepared s token generation buffer h
  | hostAck publication => exact exclusive_message_hostAck s publication h
  | presented token commit count observerQueueEmpty => exact exclusive_message_presented s token commit count observerQueueEmpty h
  | requestCopy origin => exact exclusive_message_requestCopy s origin h
  | copied copy => exact exclusive_message_copied s copy h
  | copyFailed token => exact exclusive_message_copyFailed s token h
  | completion binding origin principal payload => exact exclusive_message_completion s binding origin principal payload h
  | requestDelivery origin => exact exclusive_message_requestDelivery s origin h
  | delivered token origin commit => exact exclusive_message_delivered s token origin commit h
  | observeHost binding idle transient => exact exclusive_message_observeHost s binding idle transient h
  | composition binding node incarnation sequence started => exact exclusive_message_composition s binding node incarnation sequence started h
  | dispatchUnknown binding origin => exact exclusive_message_dispatchUnknown s binding origin h
  | remounted token => exact exclusive_message_remounted s token h
  | typedPlan bytes => exact exclusive_message_typedPlan s bytes h
  | abortCandidate candidate => exact exclusive_message_abortCandidate s candidate h
  | offer candidate => exact exclusive_message_offer s candidate h
  | loaded token effects => exact exclusive_message_loaded s token effects h
  | turnEnd => exact exclusive_message_turnEnd s h
  | checkpoint token checkpoint => exact exclusive_message_checkpoint s token checkpoint h
  | validate token receipts dispositions rebuildCommands buffer claim => exact exclusive_message_validate s token receipts dispositions rebuildCommands buffer claim h
  | activate candidate buffer => exact exclusive_message_activate s candidate buffer h
  | activationAck token => exact exclusive_message_activationAck s token h
  | revert candidate => exact exclusive_message_revert s candidate h

theorem exclusive_step (s : State) (m : Message) (h : Exclusive s) : Exclusive (step s m).state := by
  unfold step
  dsimp only
  split
  · exact h
  · change Exclusive (admitProposal s (prepare s m)).state
    unfold admitProposal
    dsimp only
    split
    · exact exclusive_prepare s m h
    · exact exclusive_fault s

theorem exclusive_trace (s : State) (ms : List Message) (h : Exclusive s) : Exclusive (trace s ms) := by
  induction ms generalizing s with
  | nil => exact h
  | cons m rest ih => exact ih _ (exclusive_step s m h)

theorem bootstrap_exclusive (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (ms : List Message) :
    Exclusive (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) ms) :=
  exclusive_trace _ ms (Or.inl rfl)

theorem bootstrap_call_nonces_nodup (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (ms : List Message) :
    (traceCallNonces (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) ms).Nodup :=
  trace_call_nonces_nodup _ ms

end LakeportSession.Supervisor.Calls
