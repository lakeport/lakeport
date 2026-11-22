import LakeportSession.Supervisor.Proofs
namespace LakeportSession.Supervisor.CopySafety
set_option autoImplicit false

/-- Expected coordinator bytes, not evidence that a physical host copied them. -/
def CopyMatches (s : State) : Prop :=
  ∀ c, s.copying = some c → lookup s.broker c.origin = some c.payload

/-- Every post-copy is inherited in full or created by the actual requestCopy
peek. It is not a retained proof field or a supplied port condition. -/
def CopyDelta (s : State) (m : Message) (next : State) : Prop :=
  ∀ c, next.copying = some c → s.copying = some c ∨
    (m = .requestCopy c.origin ∧ peek s.broker c.origin = some c.payload)

theorem delta_frame (s : State) (m : Message) (next : State) (same : next.copying = s.copying) : CopyDelta s m next := by
  intro c pending
  exact Or.inl (same.symm.trans pending)

theorem delta_clear (s : State) (m : Message) (next : State) (empty : next.copying = none) : CopyDelta s m next := by
  intro c pending
  rw [empty] at pending
  cases pending

theorem published_copying (s next : State) (actions : List Action) (published : publishActions s actions = some next) : next.copying = s.copying := by
  unfold publishActions at published
  cases found : batch s.broker actions with
  | none => simp [found] at published
  | some b => simp [found] at published; subst next; rfl

theorem delta_request (s : State) (id : OriginId) : CopyDelta s (.requestCopy id) (requestCopy s id).state := by
  unfold requestCopy
  repeat' first | (solve | exact delta_frame s _ _ rfl) | split | dsimp only
  intro current pending
  simp only [ok,Option.some.injEq] at pending
  subst current
  exact Or.inr ⟨rfl,by assumption⟩

theorem delta_begin (s : State) (m : Message) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    CopyDelta s m (beginCall s purpose bytes grant).state := by
  unfold beginCall
  repeat' first | (solve | exact delta_frame s m _ rfl) | split | dsimp only

theorem delta_fault (s : State) (m : Message) : CopyDelta s m (fault s).state := by
  unfold fault
  dsimp only
  split <;> exact delta_clear s m _ rfl

theorem delta_accepted (s : State) (m : Message) (a : Accepted) : CopyDelta s m (acceptReply s a).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact delta_frame s m _ rfl)
    | (solve | exact delta_fault s m)
    | split
    | dsimp only
  all_goals
    apply delta_frame s m _
    have same := published_copying s _ _ (by assumption)
    exact same

theorem delta_presented (s : State) (m : Message) (t : Token) (commit : PresentationCommitId) (count : Nat) (ready : Bool) :
    CopyDelta s m (presentedReply s t commit count ready).state := by
  unfold presentedReply
  repeat' first
    | (solve | exact delta_frame s m _ rfl)
    | (solve | exact delta_fault s m)
    | split
    | dsimp only
  all_goals
    apply delta_frame s m _
    have same := published_copying s _ _ (by assumption)
    exact same

theorem delta_completion (s : State) (m : Message) (id : OriginId) (principal : Nat) (p : Payload) :
    CopyDelta s m (completion s id principal p).state := by
  unfold completion
  repeat' first | (solve | exact delta_frame s m _ rfl) | split | dsimp only
  all_goals
    apply delta_frame s m _
    have same := published_copying s _ _ (by assumption)
    exact same

theorem delta_reload (s : State) (m event : Message) : CopyDelta s m (reloadStep s event).state := by
  cases event <;> simp only [reloadStep]
  all_goals repeat' first | (solve | exact delta_frame s m _ rfl) | split | dsimp only
  all_goals
    apply delta_frame s m _
    have same := published_copying s _ _ (by assumption)
    exact same

theorem delta_ack (s : State) (m : Message) (p : Publication) : CopyDelta s m (ack s p).state := by
  unfold ack
  repeat' first | (solve | exact delta_frame s m _ rfl) | (solve | exact delta_begin s m _ _ _) | split | dsimp only

theorem delta_copied (s : State) (m : Message) (c : Copy) : CopyDelta s m (copied s c).state := by
  unfold copied
  repeat' first | (solve | exact delta_frame s m _ rfl) | (solve | exact delta_clear s m _ rfl) | split | dsimp only

theorem delta_invalidate (s : State) (m : Message) (next : State) (h : CopyDelta s m next) : CopyDelta s m (invalidateCut next) := by
  unfold invalidateCut
  split <;> exact h

theorem delta_delivery_map (s : State) (m : Message) (next : State) (id : OriginId) (h : CopyDelta s m next) :
    CopyDelta s m {next with flight := next.flight.map fun f => {f with delivery := some id}} := h

theorem delta_message_drainObserver (s : State) (binding : Binding) (grant : Grant) : CopyDelta s (.drainObserver binding grant) (prepare s (.drainObserver binding grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_begin s _ _ _ _)
    | (solve | exact delta_invalidate s _ _ (delta_begin s _ _ _ _))
    | split
    | dsimp only

theorem delta_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) : CopyDelta s (.input binding bytes grant) (prepare s (.input binding bytes grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_begin s _ _ _ _)
    | (solve | exact delta_invalidate s _ _ (delta_begin s _ _ _ _))
    | split
    | dsimp only

theorem delta_message_rejected (s : State) (token : Token) : CopyDelta s (.rejected token) (prepare s (.rejected token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_reload s _ _)
    | split
    | dsimp only

theorem delta_message_accepted (s : State) (reply : Accepted) : CopyDelta s (.accepted reply) (prepare s (.accepted reply)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_accepted s _ _)
    | split
    | dsimp only

theorem delta_message_trapped (s : State) (token : Token) (failure : CallFailure) : CopyDelta s (.trapped token failure) (prepare s (.trapped token failure)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_reload s _ _)
    | (solve | exact delta_fault s _)
    | split
    | dsimp only

theorem delta_message_presentationFailed (s : State) (publication : Publication) : CopyDelta s (.presentationFailed publication) (prepare s (.presentationFailed publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_fault s _)
    | (solve | exact delta_begin s _ _ _ _)
    | split
    | dsimp only

theorem delta_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) : CopyDelta s (.remountPrepared token generation buffer) (prepare s (.remountPrepared token generation buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_fault s _)
    | split
    | dsimp only

theorem delta_message_hostAck (s : State) (publication : Publication) : CopyDelta s (.hostAck publication) (prepare s (.hostAck publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_ack s _ _)
    | split
    | dsimp only

theorem delta_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) : CopyDelta s (.presented token commit count observerQueueEmpty) (prepare s (.presented token commit count observerQueueEmpty)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_presented s _ _ _ _ _)
    | split
    | dsimp only

theorem delta_message_requestCopy (s : State) (origin : OriginId) : CopyDelta s (.requestCopy origin) (prepare s (.requestCopy origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_request s origin)
    | split
    | dsimp only

theorem delta_message_copied (s : State) (copy : Copy) : CopyDelta s (.copied copy) (prepare s (.copied copy)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_copied s _ _)
    | split
    | dsimp only

theorem delta_message_copyFailed (s : State) (token : Token) : CopyDelta s (.copyFailed token) (prepare s (.copyFailed token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | split
    | dsimp only

theorem delta_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) : CopyDelta s (.completion binding origin principal payload) (prepare s (.completion binding origin principal payload)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_completion s _ _ _ _)
    | split
    | dsimp only

theorem delta_message_requestDelivery (s : State) (origin : OriginId) : CopyDelta s (.requestDelivery origin) (prepare s (.requestDelivery origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_begin s _ _ _ _)
    | (solve | exact delta_delivery_map s _ _ origin (delta_begin s _ _ _ _))
    | split
    | dsimp only

theorem delta_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) : CopyDelta s (.delivered token origin commit) (prepare s (.delivered token origin commit)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | split
    | dsimp only

theorem delta_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) : CopyDelta s (.observeHost binding idle transient) (prepare s (.observeHost binding idle transient)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | split
    | dsimp only

theorem delta_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) : CopyDelta s (.composition binding node incarnation sequence started) (prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | split
    | dsimp only

theorem delta_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) : CopyDelta s (.dispatchUnknown binding origin) (prepare s (.dispatchUnknown binding origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | split
    | dsimp only
  all_goals
    apply delta_frame s _ _
    have same := published_copying s _ _ (by assumption)
    exact same

theorem delta_message_remounted (s : State) (token : Token) : CopyDelta s (.remounted token) (prepare s (.remounted token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_begin s _ _ _ _)
    | split
    | dsimp only

theorem delta_message_typedPlan (s : State) (bytes : ByteArray) : CopyDelta s (.typedPlan bytes) (prepare s (.typedPlan bytes)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_reload s _ _)
    | split
    | dsimp only

theorem delta_message_abortCandidate (s : State) (candidate : Nat) : CopyDelta s (.abortCandidate candidate) (prepare s (.abortCandidate candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_reload s _ _)
    | split
    | dsimp only

theorem delta_message_offer (s : State) (candidate : Candidate) : CopyDelta s (.offer candidate) (prepare s (.offer candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_reload s _ _)
    | split
    | dsimp only

theorem delta_message_loaded (s : State) (token : Token) (effects : List Command) : CopyDelta s (.loaded token effects) (prepare s (.loaded token effects)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_reload s _ _)
    | split
    | dsimp only

theorem delta_message_turnEnd (s : State)  : CopyDelta s (.turnEnd) (prepare s (.turnEnd)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_reload s _ _)
    | split
    | dsimp only

theorem delta_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) : CopyDelta s (.checkpoint token checkpoint) (prepare s (.checkpoint token checkpoint)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_reload s _ _)
    | split
    | dsimp only

theorem delta_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) : CopyDelta s (.validate token receipts dispositions rebuildCommands buffer claim) (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_reload s _ _)
    | split
    | dsimp only

theorem delta_message_activate (s : State) (candidate : Nat) (buffer : Nat) : CopyDelta s (.activate candidate buffer) (prepare s (.activate candidate buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_reload s _ _)
    | split
    | dsimp only

theorem delta_message_activationAck (s : State) (token : Token) : CopyDelta s (.activationAck token) (prepare s (.activationAck token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_reload s _ _)
    | split
    | dsimp only

theorem delta_message_revert (s : State) (candidate : Nat) : CopyDelta s (.revert candidate) (prepare s (.revert candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact delta_frame s _ _ rfl)
    | (solve | exact delta_clear s _ _ rfl)
    | (solve | exact delta_reload s _ _)
    | split
    | dsimp only

theorem prepare_copy_delta (s : State) (m : Message) : CopyDelta s m (prepare s m).state := by
  cases m with
  | drainObserver binding grant => exact delta_message_drainObserver s binding grant
  | input binding bytes grant => exact delta_message_input s binding bytes grant
  | rejected token => exact delta_message_rejected s token
  | accepted reply => exact delta_message_accepted s reply
  | trapped token failure => exact delta_message_trapped s token failure
  | presentationFailed publication => exact delta_message_presentationFailed s publication
  | remountPrepared token generation buffer => exact delta_message_remountPrepared s token generation buffer
  | hostAck publication => exact delta_message_hostAck s publication
  | presented token commit count observerQueueEmpty => exact delta_message_presented s token commit count observerQueueEmpty
  | requestCopy origin => exact delta_message_requestCopy s origin
  | copied copy => exact delta_message_copied s copy
  | copyFailed token => exact delta_message_copyFailed s token
  | completion binding origin principal payload => exact delta_message_completion s binding origin principal payload
  | requestDelivery origin => exact delta_message_requestDelivery s origin
  | delivered token origin commit => exact delta_message_delivered s token origin commit
  | observeHost binding idle transient => exact delta_message_observeHost s binding idle transient
  | composition binding node incarnation sequence started => exact delta_message_composition s binding node incarnation sequence started
  | dispatchUnknown binding origin => exact delta_message_dispatchUnknown s binding origin
  | remounted token => exact delta_message_remounted s token
  | typedPlan bytes => exact delta_message_typedPlan s bytes
  | abortCandidate candidate => exact delta_message_abortCandidate s candidate
  | offer candidate => exact delta_message_offer s candidate
  | loaded token effects => exact delta_message_loaded s token effects
  | turnEnd => exact delta_message_turnEnd s
  | checkpoint token checkpoint => exact delta_message_checkpoint s token checkpoint
  | validate token receipts dispositions rebuildCommands buffer claim => exact delta_message_validate s token receipts dispositions rebuildCommands buffer claim
  | activate candidate buffer => exact delta_message_activate s candidate buffer
  | activationAck token => exact delta_message_activationAck s token
  | revert candidate => exact delta_message_revert s candidate

theorem finalized_copy_delta (s : State) (m : Message) (r : Result) (h : CopyDelta s m r.state) :
    CopyDelta s m (withRetirements s r).state := h

theorem admitted_copy_delta (s : State) (m : Message) (r : Result) (h : CopyDelta s m r.state) :
    CopyDelta s m (admitProposal s r).state := by
  unfold admitProposal
  dsimp only
  split
  · exact finalized_copy_delta s m r h
  · exact finalized_copy_delta s m _ (delta_fault s m)

theorem step_copy_delta (s : State) (m : Message) : CopyDelta s m (step s m).state := by
  unfold step
  dsimp only
  split
  · exact delta_frame s m _ rfl
  · exact admitted_copy_delta s m _ (prepare_copy_delta s m)

theorem peek_payload_lookup (b : Broker) (id : OriginId) (p : Payload) (copied : peek b id = some p) :
    lookup b id = some p := by
  unfold peek at copied
  split at copied
  · exact copied
  · cases copied

theorem step_copy_matches (s : State) (m : Message) (h : CopyMatches s) : CopyMatches (step s m).state := by
  intro c pending
  rcases step_copy_delta s m c pending with inherited | fresh
  · exact step_payload_retained s m c.origin c.payload (h c inherited)
  · exact step_payload_retained s m c.origin c.payload (peek_payload_lookup s.broker c.origin c.payload fresh.2)

theorem trace_copy_matches (s : State) (messages : List Message) (h : CopyMatches s) : CopyMatches (trace s messages) := by
  induction messages generalizing s with
  | nil => exact h
  | cons m rest ih => exact ih _ (step_copy_matches s m h)

theorem bootstrap_copy_matches (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) (messages : List Message) :
    CopyMatches (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) :=
  trace_copy_matches _ messages (by intro c pending; cases pending)

theorem broker_go_action (b : Broker) (a : Action) (g : Go)
    (h : (LakeportSession.step b a).go = some g) : a = .commitBegin g.origin := by
  cases a <;> simp only [LakeportSession.step, enroll, releaseRecorded, commitBegin,
    withdraw, markUnknown, complete, deliveredAppCommit] at h ⊢ <;>
    repeat first | split at h | simp_all [LakeportSession.accept, LakeportSession.reject]
  all_goals try simp [LakeportSession.reject] at h
  cases h
  rfl

theorem journal_go_receipt (b : Broker) (nonce : Nat) (actions : List Action) (g : Go) (n : Nat)
    (h : Directive.dispatchGo g n ∈ journalDirectives b nonce actions) :
    n = nonce ∧ Action.commitBegin g.origin ∈ actions := by
  induction actions generalizing b with
  | nil => simp [journalDirectives] at h
  | cons a rest ih =>
    simp only [journalDirectives, List.mem_append] at h
    rcases h with here | later
    · cases found : (LakeportSession.step b a).go with
      | none => simp [found] at here
      | some actual =>
        simp only [found, Option.toList_some, List.map_cons, List.map_nil,
          List.mem_singleton, Directive.dispatchGo.injEq] at here
        rcases here with ⟨same, hn⟩
        subst actual
        exact ⟨hn, List.mem_cons.mpr (Or.inl (broker_go_action b a g found).symm)⟩
    · obtain ⟨hn, member⟩ := ih _ later
      exact ⟨hn, List.mem_cons.mpr (Or.inr member)⟩

theorem ordinary_no_dispatch (ds : List Directive) (g : Go) (nonce : Nat) :
    Directive.dispatchGo g nonce ∉ ordinaryDirectives ds := by
  induction ds with
  | nil => simp [ordinaryDirectives]
  | cons d rest ih => cases d <;> simp_all [ordinaryDirectives]

def messageCopyNonce : Message → Nat
  | .copied c => c.token.nonce
  | _ => 0

theorem step_go_receipt (s : State) (m : Message) (g : Go) (nonce : Nat)
    (emitted : Directive.dispatchGo g nonce ∈ (step s m).directives) :
    ∃ c, m = .copied c ∧ g.origin = c.origin ∧ nonce = c.token.nonce ∧
      s.copying = some c ∧ c.token.binding = s.binding := by
  have journal : Action.commitBegin g.origin ∈ (step s m).actions ∧
      nonce = messageCopyNonce m := by
    unfold step at emitted ⊢
    dsimp only at emitted ⊢
    split at emitted
    · simp at emitted
    · rename_i guard
      simp only [guard]
      rcases List.mem_append.mp emitted with ordinary | actual
      · exact False.elim (ordinary_no_dispatch _ g nonce ordinary)
      · obtain ⟨hn, member⟩ := journal_go_receipt _ _ _ g nonce actual
        exact ⟨member, hn⟩
  obtain ⟨c, hm, origin, pending, binding, _, _⟩ :=
    step_commit_copy_receipt s m g.origin journal.1
  have hn : nonce = c.token.nonce := by
    rw [hm] at journal
    exact journal.2
  exact ⟨c, hm, origin, hn, pending, binding⟩

theorem step_go_payload (s : State) (m : Message) (g : Go) (nonce : Nat)
    (valid : CopyMatches s)
    (emitted : Directive.dispatchGo g nonce ∈ (step s m).directives) :
    ∃ c, m = .copied c ∧ g.origin = c.origin ∧ nonce = c.token.nonce ∧
      s.copying = some c ∧ c.token.binding = s.binding ∧
      lookup s.broker g.origin = some c.payload := by
  obtain ⟨c, hm, origin, hn, pending, binding⟩ := step_go_receipt s m g nonce emitted
  exact ⟨c, hm, origin, hn, pending, binding, origin ▸ valid c pending⟩

/-- Logical Go envelope provenance. Physical host copying is a separate port gate. -/
theorem bootstrap_go_payload (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) (m : Message) (g : Go) (nonce : Nat)
    (emitted : Directive.dispatchGo g nonce ∈
      (step (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) m).directives) :
    ∃ c, m = .copied c ∧ g.origin = c.origin ∧ nonce = c.token.nonce ∧
      (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).copying = some c ∧
      c.token.binding = (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).binding ∧
      lookup (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).broker g.origin = some c.payload :=
  step_go_payload _ m g nonce
    (bootstrap_copy_matches binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages) emitted

end LakeportSession.Supervisor.CopySafety
