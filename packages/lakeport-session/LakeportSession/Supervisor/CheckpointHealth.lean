import LakeportSession.Supervisor.CheckpointLineage
namespace LakeportSession.Supervisor.ActivationSafety
set_option autoImplicit false

def ExportPhase (s : State) : Prop :=
  s.phase = .checkpointed ∨ s.phase = .validated ∨ s.phase = .activePendingPatch

def HasCheckpoint (s : State) : Prop :=
  ∀ r, s.reload = some r → ExportPhase s → ∃ cp, r.checkpoint = some cp

theorem has_checkpoint_frame (s next : State) (h : HasCheckpoint s)
    (reload : next.reload = s.reload) (phase : next.phase = s.phase) : HasCheckpoint next := by
  intro r present active
  exact h r (reload.symm.trans present) (by simpa only [ExportPhase, phase] using active)

theorem has_checkpoint_empty (s : State) (empty : s.reload = none) : HasCheckpoint s := by
  intro r present active
  rw [empty] at present
  cases present

theorem has_checkpoint_inactive (s : State) (inactive : ¬ExportPhase s) : HasCheckpoint s := by
  intro r present active
  exact False.elim (inactive active)

theorem has_checkpoint_fault (s : State) (h : HasCheckpoint s) : HasCheckpoint (fault s).state := by
  unfold fault
  dsimp only
  cases published : publishActions s (s.awaiting.toList.flatMap Publication.origins |>.filterMap
      (fun id => if s.broker.handedOut.contains id then none else some (.withdraw id))) with
  | none =>
    cases phase : paused s <;> simp only [Bool.false_eq_true, ↓reduceIte]
    · exact has_checkpoint_empty _ rfl
    · exact has_checkpoint_frame s _ h rfl rfl
  | some next =>
    cases phase : paused s <;> simp only [Bool.false_eq_true, ↓reduceIte]
    · exact has_checkpoint_empty _ rfl
    · exact has_checkpoint_frame s _ h rfl rfl

theorem has_checkpoint_begin (s : State) (purpose : Purpose) (bytes : ByteArray) (g : Grant) (h : HasCheckpoint s) :
    HasCheckpoint (beginCall s purpose bytes g).state := by
  unfold beginCall
  repeat' first | (solve | exact has_checkpoint_frame s _ h rfl rfl) | split | dsimp only

theorem has_checkpoint_checkpoint (s : State) (token : Token) (cp : Checkpoint) (h : HasCheckpoint s) :
    HasCheckpoint (reloadStep s (.checkpoint token cp)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | split
    | dsimp only
  intro r present active
  cases Option.some.inj present
  exact ⟨cp, rfl⟩

theorem has_checkpoint_validate (s : State) (token : Token) (receipts : List Receipt)
    (dispositions : List Disposition) (commands : List Command) (buffer : Nat) (claim : RebuildClaim) (h : HasCheckpoint s) :
    HasCheckpoint (reloadStep s (.validate token receipts dispositions commands buffer claim)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | split
    | dsimp only
  rename_i old present allowed empty
  have before : s.phase = .checkpointed := by simp_all
  have exported := h old present (Or.inl before)
  intro r installed active
  cases Option.some.inj installed
  exact exported

theorem has_checkpoint_activate (s : State) (id buffer : Nat) (h : HasCheckpoint s) :
    HasCheckpoint (reloadStep s (.activate id buffer)).state := by
  simp only [reloadStep]
  repeat' first | (solve | exact has_checkpoint_frame s _ h rfl rfl) | split | dsimp only
  have before : s.phase = .validated := by simp_all
  intro r present active
  exact h r present (Or.inr (Or.inl before))

theorem has_checkpoint_reload (s : State) (m : Message) (h : HasCheckpoint s) : HasCheckpoint (reloadStep s m).state := by
  cases m with
  | checkpoint token cp => exact has_checkpoint_checkpoint s token cp h
  | validate token receipts dispositions commands buffer claim => exact has_checkpoint_validate s token receipts dispositions commands buffer claim h
  | activate id buffer => exact has_checkpoint_activate s id buffer h
  | _ =>
    simp only [reloadStep]
    repeat' first
      | (solve | exact has_checkpoint_frame s _ h rfl rfl)
      | (solve | exact has_checkpoint_empty _ rfl)
      | (solve | apply has_checkpoint_inactive; simp [ExportPhase, ok, candidateFault])
      | split
      | dsimp only

theorem has_checkpoint_publication (s next : State) (actions : List Action) (h : HasCheckpoint s)
    (published : publishActions s actions = some next) : HasCheckpoint next := by
  obtain ⟨b, rfl⟩ := publication_frame s next actions published
  exact has_checkpoint_frame s _ h rfl rfl

theorem has_checkpoint_accepted (s : State) (a : Accepted) (h : HasCheckpoint s) : HasCheckpoint (acceptReply s a).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_fault s h)
    | split
    | dsimp only

theorem has_checkpoint_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload) (h : HasCheckpoint s) :
    HasCheckpoint (completion s id principal p).state := by
  unfold completion
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_publication s _ _ h (by assumption))
    | split
    | dsimp only

theorem has_checkpoint_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat)
    (empty : Bool) (h : HasCheckpoint s) : HasCheckpoint (presentedReply s token commit count empty).state := by
  unfold presentedReply
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_fault s h)
    | split
    | dsimp only
  rename_i next published
  obtain ⟨b, rfl⟩ := publication_frame s next _ published
  exact has_checkpoint_frame s _ h rfl rfl

theorem has_checkpoint_ack (s : State) (publication : Publication) (h : HasCheckpoint s) : HasCheckpoint (ack s publication).state := by
  unfold ack
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_begin s _ _ _ h)
    | split
    | dsimp only

theorem has_checkpoint_copy (s : State) (id : OriginId) (h : HasCheckpoint s) : HasCheckpoint (requestCopy s id).state := by
  unfold requestCopy
  repeat' first | (solve | exact has_checkpoint_frame s _ h rfl rfl) | split | dsimp only

theorem has_checkpoint_copied (s : State) (c : Copy) (h : HasCheckpoint s) : HasCheckpoint (copied s c).state := by
  unfold copied
  repeat' first | (solve | exact has_checkpoint_frame s _ h rfl rfl) | split | dsimp only

theorem has_checkpoint_invalidate (s : State) (h : HasCheckpoint s) : HasCheckpoint (invalidateCut s) := by
  unfold invalidateCut
  split
  · exact h
  · exact has_checkpoint_empty _ rfl

theorem export_message_drainObserver (s : State) (binding : Binding) (grant : Grant) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.drainObserver binding grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_invalidate _ (has_checkpoint_begin s _ _ _ h))
    | (solve | exact has_checkpoint_begin s _ _ _ h)
    | split
    | dsimp only

theorem export_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.input binding bytes grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_invalidate _ (has_checkpoint_begin s _ _ _ h))
    | (solve | exact has_checkpoint_begin s _ _ _ h)
    | split
    | dsimp only

theorem export_message_rejected (s : State) (token : Token) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.rejected token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_reload s _ h)
    | split
    | dsimp only

theorem export_message_accepted (s : State) (reply : Accepted) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.accepted reply)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_accepted s _ h)
    | split
    | dsimp only

theorem export_message_trapped (s : State) (token : Token) (failure : CallFailure) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.trapped token failure)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_reload s _ h)
    | (solve | exact has_checkpoint_fault s h)
    | split
    | dsimp only

theorem export_message_presentationFailed (s : State) (publication : Publication) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.presentationFailed publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_begin s _ _ _ h)
    | (solve | exact has_checkpoint_fault s h)
    | split
    | dsimp only

theorem export_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.remountPrepared token generation buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_fault s h)
    | split
    | dsimp only

theorem export_message_hostAck (s : State) (publication : Publication) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.hostAck publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_ack s _ h)
    | split
    | dsimp only

theorem export_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.presented token commit count observerQueueEmpty)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_presented s _ _ _ _ h)
    | split
    | dsimp only

theorem export_message_requestCopy (s : State) (origin : OriginId) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.requestCopy origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_copy s _ h)
    | split
    | dsimp only

theorem export_message_copied (s : State) (copy : Copy) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.copied copy)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_copied s _ h)
    | split
    | dsimp only

theorem export_message_copyFailed (s : State) (token : Token) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.copyFailed token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | split
    | dsimp only

theorem export_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.completion binding origin principal payload)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_completion s _ _ _ h)
    | split
    | dsimp only

theorem export_message_requestDelivery (s : State) (origin : OriginId) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.requestDelivery origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_begin s _ _ _ h)
    | split
    | dsimp only

theorem export_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.delivered token origin commit)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | split
    | dsimp only

theorem export_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.observeHost binding idle transient)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | split
    | dsimp only

theorem export_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | split
    | dsimp only

theorem export_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.dispatchUnknown binding origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_publication s _ _ h (by assumption))
    | split
    | dsimp only

theorem export_message_remounted (s : State) (token : Token) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.remounted token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact has_checkpoint_frame s _ h rfl rfl)
    | (solve | exact has_checkpoint_empty _ rfl)
    | (solve | exact has_checkpoint_begin s _ _ _ h)
    | split
    | dsimp only

theorem export_message_typedPlan (s : State) (bytes : ByteArray) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.typedPlan bytes)).state := by
  simp only [prepare]
  exact has_checkpoint_reload s _ h

theorem export_message_abortCandidate (s : State) (candidate : Nat) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.abortCandidate candidate)).state := by
  simp only [prepare]
  exact has_checkpoint_reload s _ h

theorem export_message_offer (s : State) (candidate : Candidate) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.offer candidate)).state := by
  simp only [prepare]
  exact has_checkpoint_reload s _ h

theorem export_message_loaded (s : State) (token : Token) (effects : List Command) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.loaded token effects)).state := by
  simp only [prepare]
  exact has_checkpoint_reload s _ h

theorem export_message_turnEnd (s : State)  (h : HasCheckpoint s) : HasCheckpoint (prepare s (.turnEnd)).state := by
  simp only [prepare]
  exact has_checkpoint_reload s _ h

theorem export_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.checkpoint token checkpoint)).state := by
  simp only [prepare]
  exact has_checkpoint_reload s _ h

theorem export_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)).state := by
  simp only [prepare]
  exact has_checkpoint_reload s _ h

theorem export_message_activate (s : State) (candidate : Nat) (buffer : Nat) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.activate candidate buffer)).state := by
  simp only [prepare]
  exact has_checkpoint_reload s _ h

theorem export_message_activationAck (s : State) (token : Token) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.activationAck token)).state := by
  simp only [prepare]
  exact has_checkpoint_reload s _ h

theorem export_message_revert (s : State) (candidate : Nat) (h : HasCheckpoint s) : HasCheckpoint (prepare s (.revert candidate)).state := by
  simp only [prepare]
  exact has_checkpoint_reload s _ h

theorem prepare_has_checkpoint (s : State) (m : Message) (h : HasCheckpoint s) : HasCheckpoint (prepare s m).state := by
  cases m with
  | drainObserver binding grant => exact export_message_drainObserver s binding grant h
  | input binding bytes grant => exact export_message_input s binding bytes grant h
  | rejected token => exact export_message_rejected s token h
  | accepted reply => exact export_message_accepted s reply h
  | trapped token failure => exact export_message_trapped s token failure h
  | presentationFailed publication => exact export_message_presentationFailed s publication h
  | remountPrepared token generation buffer => exact export_message_remountPrepared s token generation buffer h
  | hostAck publication => exact export_message_hostAck s publication h
  | presented token commit count observerQueueEmpty => exact export_message_presented s token commit count observerQueueEmpty h
  | requestCopy origin => exact export_message_requestCopy s origin h
  | copied copy => exact export_message_copied s copy h
  | copyFailed token => exact export_message_copyFailed s token h
  | completion binding origin principal payload => exact export_message_completion s binding origin principal payload h
  | requestDelivery origin => exact export_message_requestDelivery s origin h
  | delivered token origin commit => exact export_message_delivered s token origin commit h
  | observeHost binding idle transient => exact export_message_observeHost s binding idle transient h
  | composition binding node incarnation sequence started => exact export_message_composition s binding node incarnation sequence started h
  | dispatchUnknown binding origin => exact export_message_dispatchUnknown s binding origin h
  | remounted token => exact export_message_remounted s token h
  | typedPlan bytes => exact export_message_typedPlan s bytes h
  | abortCandidate candidate => exact export_message_abortCandidate s candidate h
  | offer candidate => exact export_message_offer s candidate h
  | loaded token effects => exact export_message_loaded s token effects h
  | turnEnd => exact export_message_turnEnd s h
  | checkpoint token checkpoint => exact export_message_checkpoint s token checkpoint h
  | validate token receipts dispositions rebuildCommands buffer claim => exact export_message_validate s token receipts dispositions rebuildCommands buffer claim h
  | activate candidate buffer => exact export_message_activate s candidate buffer h
  | activationAck token => exact export_message_activationAck s token h
  | revert candidate => exact export_message_revert s candidate h

theorem export_finalized (s : State) (r : Result) (h : HasCheckpoint r.state) : HasCheckpoint (withRetirements s r).state := h

theorem export_admitted (s : State) (r : Result) (old : HasCheckpoint s) (h : HasCheckpoint r.state) :
    HasCheckpoint (admitProposal s r).state := by
  unfold admitProposal
  dsimp only
  split
  · exact export_finalized s r h
  · exact export_finalized s _ (has_checkpoint_fault s old)

theorem step_has_checkpoint (s : State) (m : Message) (h : HasCheckpoint s) : HasCheckpoint (step s m).state := by
  unfold step
  dsimp only
  split
  · exact h
  · exact export_admitted s _ h (prepare_has_checkpoint s m h)

theorem trace_has_checkpoint (s : State) (messages : List Message) (h : HasCheckpoint s) : HasCheckpoint (trace s messages) := by
  induction messages generalizing s with
  | nil => exact h
  | cons m rest ih => exact ih _ (step_has_checkpoint s m h)

theorem bootstrap_has_checkpoint (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) (messages : List Message) :
    HasCheckpoint (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) :=
  trace_has_checkpoint _ messages (has_checkpoint_empty _ rfl)

theorem bootstrap_checkpoint_phase_origin (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) (r : Reload)
    (present : (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).reload = some r)
    (active : ExportPhase (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages)) :
    ∃ cp, r.checkpoint = some cp ∧ ∃ prior later m, messages = prior ++ (m :: later) ∧
      CheckpointAdmissionEvent (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) prior) m (checkpointKey r) cp := by
  obtain ⟨cp, found⟩ := bootstrap_has_checkpoint binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages r present active
  exact ⟨cp, found, bootstrap_checkpoint_origin binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages r cp present found⟩

/-- The admitted checkpoint precedes the admitted validation, with exact export
key/bytes retained through the intervening model transitions. -/
theorem bootstrap_validation_checkpoint_order (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) (r : Reload)
    (present : (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).reload = some r)
    (active : ValidatedPhase (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages)) :
    ∃ cp priorV laterV validation priorC laterC checkpoint,
      r.checkpoint = some cp ∧ messages = priorV ++ (validation :: laterV) ∧
      ValidationAdmissionEvent (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) priorV) validation r ∧
      priorV = priorC ++ (checkpoint :: laterC) ∧
      CheckpointAdmissionEvent (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) priorC) checkpoint (checkpointKey r) cp := by
  obtain ⟨cp, found⟩ := bootstrap_has_checkpoint binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages r present (Or.inr active)
  obtain ⟨priorV, laterV, validation, positionV, admittedV⟩ :=
    bootstrap_validated_admission_origin binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages r present active
  have validationEvent := admittedV
  obtain ⟨token, receipts, dispositions, commands, buffer, claim, old, hm, good, next, previous, phase, policyCheck, checked, empty, reseed, jobs, sameJobs, same⟩ := admittedV
  have oldCp : old.checkpoint = some cp := by simpa only [same] using found
  have sameKey : checkpointKey old = checkpointKey r := by rw [same]; rfl
  obtain ⟨priorC, laterC, checkpoint, positionC, admittedC⟩ :=
    bootstrap_checkpoint_origin binding artifact grants budget commit presentation generation ready idle policy jobsLeft priorV old cp previous oldCp
  rw [sameKey] at admittedC
  exact ⟨cp, priorV, laterV, validation, priorC, laterC, checkpoint, found, positionV, validationEvent, positionC, admittedC⟩

end LakeportSession.Supervisor.ActivationSafety
