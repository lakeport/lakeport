import LakeportSession.Supervisor.ActivationAdequacy
namespace LakeportSession.Supervisor.ActivationSafety
set_option autoImplicit false

def ValidatedPhase (s : State) : Prop := s.phase = .validated ∨ s.phase = .activePendingPatch

/-- Full Reload identity, not only candidate IDs, is inherited. -/
def ValidationInherited (before after : State) : Prop :=
  ∀ r, after.reload = some r → ValidatedPhase after → before.reload = some r ∧ ValidatedPhase before

/-- Fresh validation is an actual successful protocol event; receipt truth is not
claimed by this closed coordinator model. -/
def ValidationDelta (s : State) (m : Message) (result : Result) : Prop :=
  ValidationInherited s result.state ∨
    ∃ token receipts dispositions commands buffer claim,
      m = .validate token receipts dispositions commands buffer claim ∧ result.error = none

theorem validation_inherited_frame (s next : State) (reload : next.reload = s.reload)
    (phase : next.phase = s.phase) : ValidationInherited s next := by
  intro r present active
  exact ⟨reload.symm.trans present, by simpa only [ValidatedPhase, phase] using active⟩

theorem validation_inherited_empty (s next : State) (empty : next.reload = none) :
    ValidationInherited s next := by
  intro r present active
  rw [empty] at present
  cases present

theorem validation_inherited_inactive (s next : State) (inactive : ¬ValidatedPhase next) :
    ValidationInherited s next := by
  intro r present active
  exact False.elim (inactive active)

theorem reply_phase_not_validated (s : State) :
    ¬((if s.phase == .offered || s.phase == .loaded then s.phase else .serving) = Phase.validated ∨
      (if s.phase == .offered || s.phase == .loaded then s.phase else .serving) = Phase.activePendingPatch) := by
  cases found : s.phase <;> simp

theorem retained_phase_not_validated (s : State)
    (allowed : (s.phase == .offered || s.phase == .loaded) = true) : ¬ValidatedPhase s := by
  cases found : s.phase <;> simp [ValidatedPhase, found] at allowed ⊢

theorem validation_inherited_fault (s : State) : ValidationInherited s (fault s).state := by
  unfold fault
  dsimp only
  cases published : publishActions s (s.awaiting.toList.flatMap Publication.origins |>.filterMap
      (fun id => if s.broker.handedOut.contains id then none else some (.withdraw id))) with
  | none =>
    cases phase : paused s <;> simp only [Bool.false_eq_true, ↓reduceIte]
    · exact validation_inherited_empty s _ rfl
    · exact validation_inherited_frame s _ rfl rfl
  | some next =>
    cases phase : paused s <;> simp only [Bool.false_eq_true, ↓reduceIte]
    · exact validation_inherited_empty s _ rfl
    · exact validation_inherited_frame s _ rfl rfl

theorem serving_not_validated : ¬(Phase.serving = .validated ∨ Phase.serving = .activePendingPatch) := by decide

theorem accepted_validation_cases (s : State) (a : Accepted) :
    (acceptReply s a).state = s ∨ (acceptReply s a).state = (fault s).state ∨
      ¬ValidatedPhase (acceptReply s a).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr (Or.inl rfl))
    | (solve | exact Or.inr (Or.inr (reply_phase_not_validated s)))
    | (solve | exact Or.inr (Or.inr serving_not_validated))
    | (solve | exact Or.inr (Or.inr (retained_phase_not_validated s (by assumption))))
    | split
    | dsimp only

theorem validation_inherited_accepted (s : State) (a : Accepted) :
    ValidationInherited s (acceptReply s a).state := by
  rcases accepted_validation_cases s a with unchanged | failed | inactive
  · rw [unchanged]; exact validation_inherited_frame s s rfl rfl
  · rw [failed]; exact validation_inherited_fault s
  · exact validation_inherited_inactive s _ inactive

theorem validation_inherited_trans (a b c : State) (first : ValidationInherited a b)
    (second : ValidationInherited b c) : ValidationInherited a c := by
  intro r present active
  obtain ⟨old, before⟩ := second r present active
  exact first r old before

theorem validation_inherited_begin (s : State) (purpose : Purpose) (bytes : ByteArray) (g : Grant) :
    ValidationInherited s (beginCall s purpose bytes g).state := by
  unfold beginCall
  repeat' first | (solve | exact validation_inherited_frame s _ rfl rfl) | split | dsimp only

theorem validation_inherited_publication (s next : State) (actions : List Action)
    (published : publishActions s actions = some next) : ValidationInherited s next := by
  obtain ⟨b, rfl⟩ := publication_frame s next actions published
  exact validation_inherited_frame s _ rfl rfl

theorem validation_inherited_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload) :
    ValidationInherited s (completion s id principal p).state := by
  unfold completion
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_publication s _ _ (by assumption))
    | split
    | dsimp only

theorem validation_inherited_presented (s : State) (t : Token) (commit : PresentationCommitId)
    (count : Nat) (empty : Bool) : ValidationInherited s (presentedReply s t commit count empty).state := by
  unfold presentedReply
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_fault s)
    | split
    | dsimp only
  rename_i next published
  obtain ⟨b, rfl⟩ := publication_frame s next _ published
  exact validation_inherited_frame s _ rfl rfl

theorem validation_inherited_ack (s : State) (publication : Publication) : ValidationInherited s (ack s publication).state := by
  unfold ack
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_begin s _ _ _)
    | split
    | dsimp only

theorem validation_inherited_copy (s : State) (id : OriginId) : ValidationInherited s (requestCopy s id).state := by
  unfold requestCopy
  repeat' first | (solve | exact validation_inherited_frame s _ rfl rfl) | split | dsimp only

theorem validation_inherited_copied (s : State) (c : Copy) : ValidationInherited s (copied s c).state := by
  unfold copied
  repeat' first | (solve | exact validation_inherited_frame s _ rfl rfl) | split | dsimp only

theorem validation_inherited_invalidate (s : State) : ValidationInherited s (invalidateCut s) := by
  unfold invalidateCut
  split
  · exact validation_inherited_frame s s rfl rfl
  · exact validation_inherited_empty s _ rfl

theorem validation_inherited_revert (s : State) (candidate : Nat) : ValidationInherited s (reloadStep s (.revert candidate)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | split
    | dsimp only

theorem validation_delta_validate (s : State) (token : Token) (receipts : List Receipt)
    (dispositions : List Disposition) (commands : List Command) (buffer : Nat) (claim : RebuildClaim) :
    ValidationDelta s (.validate token receipts dispositions commands buffer claim)
      (reloadStep s (.validate token receipts dispositions commands buffer claim)) := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact Or.inl (validation_inherited_frame s _ rfl rfl))
    | (solve | exact Or.inl (validation_inherited_empty s _ rfl))
    | (solve | exact Or.inr ⟨token, receipts, dispositions, commands, buffer, claim, rfl, rfl⟩)
    | (solve | apply Or.inl; apply validation_inherited_inactive; simp [ValidatedPhase, candidateFault])
    | split
    | dsimp only

theorem validation_delta_activate (s : State) (id buffer : Nat) :
    ValidationDelta s (.activate id buffer) (reloadStep s (.activate id buffer)) := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact Or.inl (validation_inherited_frame s _ rfl rfl))
    | split
    | dsimp only
  rename_i r present xcut cut found allowed
  have before : s.phase = .validated := by simp_all
  apply Or.inl
  intro fresh same active
  exact ⟨same, Or.inl before⟩

theorem validation_delta_reload (s : State) (m : Message) : ValidationDelta s m (reloadStep s m) := by
  cases m with
  | validate token receipts dispositions commands buffer claim =>
    exact validation_delta_validate s token receipts dispositions commands buffer claim
  | activate id buffer => exact validation_delta_activate s id buffer
  | _ =>
    simp only [reloadStep]
    repeat' first
      | (solve | exact Or.inl (validation_inherited_frame s _ rfl rfl))
      | (solve | exact Or.inl (validation_inherited_empty s _ rfl))
      | (solve | apply Or.inl; apply validation_inherited_inactive; simp [ValidatedPhase, ok, candidateFault])
      | split
      | dsimp only

theorem inherit_message_drainObserver (s : State) (binding : Binding) (grant : Grant) : ValidationInherited s (prepare s (.drainObserver binding grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | (solve | exact validation_inherited_trans s _ _ (validation_inherited_begin s _ _ _) (validation_inherited_invalidate _))
    | (solve | exact validation_inherited_begin s _ _ _)
    | split
    | dsimp only

theorem inherit_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) : ValidationInherited s (prepare s (.input binding bytes grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | (solve | exact validation_inherited_trans s _ _ (validation_inherited_begin s _ _ _) (validation_inherited_invalidate _))
    | (solve | exact validation_inherited_begin s _ _ _)
    | split
    | dsimp only

theorem inherit_message_rejected (s : State) (token : Token) : ValidationInherited s (prepare s (.rejected token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | (solve | exact validation_inherited_revert s _)
    | split
    | dsimp only

theorem inherit_message_accepted (s : State) (reply : Accepted) : ValidationInherited s (prepare s (.accepted reply)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | (solve | exact validation_inherited_accepted s _)
    | split
    | dsimp only

theorem inherit_message_trapped (s : State) (token : Token) (failure : CallFailure) : ValidationInherited s (prepare s (.trapped token failure)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | (solve | exact validation_inherited_revert s _)
    | (solve | exact validation_inherited_fault s)
    | split
    | dsimp only

theorem inherit_message_presentationFailed (s : State) (publication : Publication) : ValidationInherited s (prepare s (.presentationFailed publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | (solve | exact validation_inherited_begin s _ _ _)
    | (solve | exact validation_inherited_fault s)
    | split
    | dsimp only

theorem inherit_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) : ValidationInherited s (prepare s (.remountPrepared token generation buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | (solve | exact validation_inherited_fault s)
    | split
    | dsimp only

theorem inherit_message_hostAck (s : State) (publication : Publication) : ValidationInherited s (prepare s (.hostAck publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | (solve | exact validation_inherited_ack s _)
    | split
    | dsimp only

theorem inherit_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) : ValidationInherited s (prepare s (.presented token commit count observerQueueEmpty)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | (solve | exact validation_inherited_presented s _ _ _ _)
    | split
    | dsimp only

theorem inherit_message_requestCopy (s : State) (origin : OriginId) : ValidationInherited s (prepare s (.requestCopy origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | (solve | exact validation_inherited_copy s _)
    | split
    | dsimp only

theorem inherit_message_copied (s : State) (copy : Copy) : ValidationInherited s (prepare s (.copied copy)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | (solve | exact validation_inherited_copied s _)
    | split
    | dsimp only

theorem inherit_message_copyFailed (s : State) (token : Token) : ValidationInherited s (prepare s (.copyFailed token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | split
    | dsimp only

theorem inherit_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) : ValidationInherited s (prepare s (.completion binding origin principal payload)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | (solve | exact validation_inherited_completion s _ _ _)
    | split
    | dsimp only

theorem inherit_message_requestDelivery (s : State) (origin : OriginId) : ValidationInherited s (prepare s (.requestDelivery origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | (solve | exact validation_inherited_begin s _ _ _)
    | split
    | dsimp only

theorem inherit_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) : ValidationInherited s (prepare s (.delivered token origin commit)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | split
    | dsimp only

theorem inherit_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) : ValidationInherited s (prepare s (.observeHost binding idle transient)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | split
    | dsimp only

theorem inherit_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) : ValidationInherited s (prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | split
    | dsimp only

theorem inherit_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) : ValidationInherited s (prepare s (.dispatchUnknown binding origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | (solve | exact validation_inherited_publication s _ _ (by assumption))
    | split
    | dsimp only

theorem inherit_message_remounted (s : State) (token : Token) : ValidationInherited s (prepare s (.remounted token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact validation_inherited_frame s _ rfl rfl)
    | (solve | exact validation_inherited_empty s _ rfl)
    | (solve | exact validation_inherited_begin s _ _ _)
    | split
    | dsimp only

theorem prepare_validation_delta (s : State) (m : Message) : ValidationDelta s m (prepare s m) := by
  cases m with
  | drainObserver binding grant => exact Or.inl (inherit_message_drainObserver s binding grant)
  | input binding bytes grant => exact Or.inl (inherit_message_input s binding bytes grant)
  | rejected token => exact Or.inl (inherit_message_rejected s token)
  | accepted reply => exact Or.inl (inherit_message_accepted s reply)
  | trapped token failure => exact Or.inl (inherit_message_trapped s token failure)
  | presentationFailed publication => exact Or.inl (inherit_message_presentationFailed s publication)
  | remountPrepared token generation buffer => exact Or.inl (inherit_message_remountPrepared s token generation buffer)
  | hostAck publication => exact Or.inl (inherit_message_hostAck s publication)
  | presented token commit count observerQueueEmpty => exact Or.inl (inherit_message_presented s token commit count observerQueueEmpty)
  | requestCopy origin => exact Or.inl (inherit_message_requestCopy s origin)
  | copied copy => exact Or.inl (inherit_message_copied s copy)
  | copyFailed token => exact Or.inl (inherit_message_copyFailed s token)
  | completion binding origin principal payload => exact Or.inl (inherit_message_completion s binding origin principal payload)
  | requestDelivery origin => exact Or.inl (inherit_message_requestDelivery s origin)
  | delivered token origin commit => exact Or.inl (inherit_message_delivered s token origin commit)
  | observeHost binding idle transient => exact Or.inl (inherit_message_observeHost s binding idle transient)
  | composition binding node incarnation sequence started => exact Or.inl (inherit_message_composition s binding node incarnation sequence started)
  | dispatchUnknown binding origin => exact Or.inl (inherit_message_dispatchUnknown s binding origin)
  | remounted token => exact Or.inl (inherit_message_remounted s token)
  | typedPlan bytes =>
    simp only [prepare]
    exact validation_delta_reload s _
  | abortCandidate candidate =>
    simp only [prepare]
    exact validation_delta_reload s _
  | offer candidate =>
    simp only [prepare]
    exact validation_delta_reload s _
  | loaded token effects =>
    simp only [prepare]
    exact validation_delta_reload s _
  | turnEnd =>
    simp only [prepare]
    exact validation_delta_reload s _
  | checkpoint token checkpoint =>
    simp only [prepare]
    exact validation_delta_reload s _
  | validate token receipts dispositions rebuildCommands buffer claim =>
    simp only [prepare]
    exact validation_delta_reload s _
  | activate candidate buffer =>
    simp only [prepare]
    exact validation_delta_reload s _
  | activationAck token =>
    simp only [prepare]
    exact validation_delta_reload s _
  | revert candidate =>
    simp only [prepare]
    exact validation_delta_reload s _

theorem finalized_validation_delta (s : State) (m : Message) (r : Result)
    (h : ValidationDelta s m r) : ValidationDelta s m (withRetirements s r) := h

theorem admitted_validation_delta (s : State) (m : Message) (r : Result)
    (h : ValidationDelta s m r) : ValidationDelta s m (admitProposal s r) := by
  unfold admitProposal
  dsimp only
  split
  · exact finalized_validation_delta s m r h
  · exact finalized_validation_delta s m _ (Or.inl (validation_inherited_fault s))

theorem step_validation_delta (s : State) (m : Message) : ValidationDelta s m (step s m) := by
  unfold step
  dsimp only
  split
  · exact Or.inl (validation_inherited_frame s s rfl rfl)
  · exact admitted_validation_delta s m _ (prepare_validation_delta s m)

/-- Actual event positions, with full retained Reload identity. -/
def ValidationSeen (s : State) : List Message → Reload → Prop
  | [], _ => False
  | m :: rest, r =>
    (∃ token receipts dispositions commands buffer claim,
      m = .validate token receipts dispositions commands buffer claim ∧
      (step s m).error = none ∧ (step s m).state.reload = some r) ∨
    ValidationSeen (step s m).state rest r

theorem trace_validation_origin (s : State) (messages : List Message) (r : Reload)
    (present : (trace s messages).reload = some r) (active : ValidatedPhase (trace s messages)) :
    (s.reload = some r ∧ ValidatedPhase s) ∨ ValidationSeen s messages r := by
  induction messages generalizing s with
  | nil => exact Or.inl ⟨present, active⟩
  | cons m rest ih =>
    rcases ih (step s m).state present active with before | seen
    · rcases step_validation_delta s m with inherited | fresh
      · exact Or.inl (inherited r before.1 before.2)
      · obtain ⟨token, receipts, dispositions, commands, buffer, claim, hm, good⟩ := fresh
        exact Or.inr (Or.inl ⟨token, receipts, dispositions, commands, buffer, claim, hm, good, before.1⟩)
    · exact Or.inr (Or.inr seen)

theorem validation_seen_position (s : State) (messages : List Message) (r : Reload)
    (seen : ValidationSeen s messages r) :
    ∃ prior later token receipts dispositions commands buffer claim,
      messages = prior ++ (.validate token receipts dispositions commands buffer claim :: later) ∧
      (step (trace s prior) (.validate token receipts dispositions commands buffer claim)).error = none ∧
      (step (trace s prior) (.validate token receipts dispositions commands buffer claim)).state.reload = some r := by
  induction messages generalizing s with
  | nil => cases seen
  | cons m rest ih =>
    rcases seen with head | tail
    · obtain ⟨token, receipts, dispositions, commands, buffer, claim, hm, good, present⟩ := head
      refine ⟨[], rest, token, receipts, dispositions, commands, buffer, claim, ?_, ?_, ?_⟩
      · simp only [List.nil_append, hm]
      · simpa only [trace, hm] using good
      · simpa only [trace, hm] using present
    · obtain ⟨prior, later, token, receipts, dispositions, commands, buffer, claim, position, good, present⟩ := ih _ tail
      exact ⟨m :: prior, later, token, receipts, dispositions, commands, buffer, claim,
        congrArg (List.cons m) position, good, present⟩

theorem bootstrap_validated_origin (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) (r : Reload)
    (present : (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).reload = some r)
    (active : ValidatedPhase (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages)) :
    ∃ prior later token receipts dispositions commands buffer claim,
      messages = prior ++ (.validate token receipts dispositions commands buffer claim :: later) ∧
      (step (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) prior)
        (.validate token receipts dispositions commands buffer claim)).error = none ∧
      (step (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) prior)
        (.validate token receipts dispositions commands buffer claim)).state.reload = some r := by
  rcases trace_validation_origin _ messages r present active with initial | seen
  · simp [ValidatedPhase, bootstrap] at initial
  · exact validation_seen_position _ messages r seen

theorem fault_error (s : State) : (fault s).error = some .appContractFault := by
  unfold fault
  repeat' first | (solve | rfl) | split | dsimp only

theorem admitted_success_reload (s : State) (r : Result)
    (success : (admitProposal s r).error = none) : (admitProposal s r).state.reload = r.state.reload := by
  unfold admitProposal at success ⊢
  dsimp only at success ⊢
  split at success
  · rename_i allowed
    simp only [allowed]
    rfl
  · change (fault s).error = none at success
    rw [fault_error] at success
    cases success

theorem step_success_reload (s : State) (m : Message) (success : (step s m).error = none) :
    (step s m).state.reload = (prepare s m).state.reload := by
  unfold step at success ⊢
  dsimp only at success ⊢
  split at success
  · rename_i guard
    change (prepare s m).error = none at success
    simp [success] at guard
  · rename_i guard
    simp only [guard]
    exact admitted_success_reload s _ success

/-- Derived executable checks at the actual rebuild-validation source. Receipt
truth, decoder correctness and observation equivalence remain separate port gates. -/
theorem validate_admission (s : State) (token : Token) (receipts : List Receipt)
    (dispositions : List Disposition) (commands : List Command) (buffer : Nat) (claim : RebuildClaim)
    (success : (reloadStep s (.validate token receipts dispositions commands buffer claim)).error = none) :
    ∃ old, s.reload = some old ∧ s.phase = .checkpointed ∧
      policyOK s old.candidate receipts = true ∧ dispositionsOK s old.candidate dispositions = true ∧
      commands = [] ∧ claim.reseed = true ∧ claim.oldJobsLeft = s.observerJobsLeft ∧ claim.newJobsLeft = claim.oldJobsLeft ∧
      (reloadStep s (.validate token receipts dispositions commands buffer claim)).state.reload =
        some {old with dispositions := dispositions, patchBuffer := some buffer, rebuildClaim := some claim} := by
  simp only [reloadStep] at success ⊢
  repeat' first
    | split at success
    | (solve | simp [reject, candidateFault] at success)
    | dsimp only at success
  rename_i old present allowed empty
  have checks : s.phase = .checkpointed ∧ policyOK s old.candidate receipts = true ∧
      dispositionsOK s old.candidate dispositions = true ∧ commands = [] ∧ claim.reseed = true ∧
      claim.oldJobsLeft = s.observerJobsLeft ∧ claim.newJobsLeft = claim.oldJobsLeft := by
    simp_all
  refine ⟨old, present, checks.1, checks.2.1, checks.2.2.1, checks.2.2.2.1,
    checks.2.2.2.2.1, checks.2.2.2.2.2.1, checks.2.2.2.2.2.2, ?_⟩
  simp_all [ok]
  split
  · omega
  · rfl

theorem step_validate_admission (s : State) (token : Token) (receipts : List Receipt)
    (dispositions : List Disposition) (commands : List Command) (buffer : Nat) (claim : RebuildClaim)
    (success : (step s (.validate token receipts dispositions commands buffer claim)).error = none) :
    ∃ old, s.reload = some old ∧ s.phase = .checkpointed ∧
      policyOK s old.candidate receipts = true ∧ dispositionsOK s old.candidate dispositions = true ∧
      commands = [] ∧ claim.reseed = true ∧ claim.oldJobsLeft = s.observerJobsLeft ∧ claim.newJobsLeft = claim.oldJobsLeft ∧
      (step s (.validate token receipts dispositions commands buffer claim)).state.reload =
        some {old with dispositions := dispositions, patchBuffer := some buffer, rebuildClaim := some claim} := by
  have raw := (step_success_flight s (.validate token receipts dispositions commands buffer claim) success).2
  obtain ⟨old, present, phase, policy, disposition, empty, reseed, jobs, sameJobs, next⟩ :=
    validate_admission s token receipts dispositions commands buffer claim raw
  exact ⟨old, present, phase, policy, disposition, empty, reseed, jobs, sameJobs,
    (step_success_reload s (.validate token receipts dispositions commands buffer claim) success).trans next⟩

/-- Executable admission facts at a concrete historical source. The full Reload
record equality binds candidate, cut, checkpoint and retained old ownership. -/
def ValidationAdmissionEvent (s : State) (m : Message) (r : Reload) : Prop :=
  ∃ token receipts dispositions commands buffer claim old,
    m = .validate token receipts dispositions commands buffer claim ∧
    (step s m).error = none ∧ (step s m).state.reload = some r ∧
    s.reload = some old ∧ s.phase = .checkpointed ∧
    policyOK s old.candidate receipts = true ∧ dispositionsOK s old.candidate dispositions = true ∧
    commands = [] ∧ claim.reseed = true ∧ claim.oldJobsLeft = s.observerJobsLeft ∧ claim.newJobsLeft = claim.oldJobsLeft ∧
    r = {old with dispositions := dispositions, patchBuffer := some buffer, rebuildClaim := some claim}

theorem validation_admission_event (s : State) (token : Token) (receipts : List Receipt)
    (dispositions : List Disposition) (commands : List Command) (buffer : Nat) (claim : RebuildClaim) (r : Reload)
    (success : (step s (.validate token receipts dispositions commands buffer claim)).error = none)
    (present : (step s (.validate token receipts dispositions commands buffer claim)).state.reload = some r) :
    ValidationAdmissionEvent s (.validate token receipts dispositions commands buffer claim) r := by
  obtain ⟨old, previous, phase, policy, disposition, empty, reseed, jobs, sameJobs, next⟩ :=
    step_validate_admission s token receipts dispositions commands buffer claim success
  exact ⟨token, receipts, dispositions, commands, buffer, claim, old, rfl, success, present,
    previous, phase, policy, disposition, empty, reseed, jobs, sameJobs,
    Option.some.inj (present.symm.trans next)⟩

theorem bootstrap_validated_admission_origin (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) (r : Reload)
    (present : (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).reload = some r)
    (active : ValidatedPhase (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages)) :
    ∃ prior later m, messages = prior ++ (m :: later) ∧
      ValidationAdmissionEvent (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) prior) m r := by
  obtain ⟨prior, later, token, receipts, dispositions, commands, buffer, claim, position, good, next⟩ :=
    bootstrap_validated_origin binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages r present active
  exact ⟨prior, later, .validate token receipts dispositions commands buffer claim, position,
    validation_admission_event _ token receipts dispositions commands buffer claim r good next⟩

end LakeportSession.Supervisor.ActivationSafety
