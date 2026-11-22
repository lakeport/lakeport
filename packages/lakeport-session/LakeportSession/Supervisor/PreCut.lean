import LakeportSession.Supervisor.ActivationAdequacy
namespace LakeportSession.Supervisor.ActivationSafety
set_option autoImplicit false

def PreCutPhase (s : State) : Prop := s.phase = .offered ∨ s.phase = .loaded

/-- Fresh pre-cut candidates cannot retain an export from a previous seam. -/
def PreCutEmpty (s : State) : Prop :=
  ∀ r, s.reload = some r → PreCutPhase s → r.cut = none ∧ r.checkpoint = none

theorem precut_frame (s next : State) (h : PreCutEmpty s)
    (reload : next.reload = s.reload) (phase : next.phase = s.phase) : PreCutEmpty next := by
  intro r present before
  exact h r (reload.symm.trans present) (by simpa only [PreCutPhase, phase] using before)

theorem precut_empty (s : State) (empty : s.reload = none) : PreCutEmpty s := by
  intro r present before
  rw [empty] at present
  cases present

theorem precut_inactive (s : State) (inactive : ¬PreCutPhase s) : PreCutEmpty s := by
  intro r present before
  exact False.elim (inactive before)

theorem precut_begin (s : State) (purpose : Purpose) (bytes : ByteArray) (g : Grant) (h : PreCutEmpty s) :
    PreCutEmpty (beginCall s purpose bytes g).state := by
  unfold beginCall
  repeat' first | (solve | exact precut_frame s _ h rfl rfl) | split | dsimp only

theorem precut_fault (s : State) (h : PreCutEmpty s) : PreCutEmpty (fault s).state := by
  unfold fault
  dsimp only
  cases published : publishActions s (s.awaiting.toList.flatMap Publication.origins |>.filterMap
      (fun id => if s.broker.handedOut.contains id then none else some (.withdraw id))) with
  | none =>
    cases phase : paused s <;> simp only [Bool.false_eq_true, ↓reduceIte]
    · exact precut_empty _ rfl
    · exact precut_frame s _ h rfl rfl
  | some next =>
    cases phase : paused s <;> simp only [Bool.false_eq_true, ↓reduceIte]
    · exact precut_empty _ rfl
    · exact precut_frame s _ h rfl rfl

theorem precut_offer (s : State) (c : Candidate) (h : PreCutEmpty s) : PreCutEmpty (reloadStep s (.offer c)).state := by
  simp only [reloadStep]
  repeat' first | (solve | exact precut_frame s _ h rfl rfl) | split | dsimp only
  intro r present before
  cases Option.some.inj present
  exact ⟨rfl, rfl⟩

theorem precut_loaded (s : State) (token : Token) (effects : List Command) (h : PreCutEmpty s) :
    PreCutEmpty (reloadStep s (.loaded token effects)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | split
    | dsimp only
  have before : s.phase = .offered := by simp_all
  intro r present phase
  exact h r present (Or.inl before)

theorem precut_reload (s : State) (m : Message) (h : PreCutEmpty s) : PreCutEmpty (reloadStep s m).state := by
  cases m with
  | offer c => exact precut_offer s c h
  | loaded token effects => exact precut_loaded s token effects h
  | _ =>
    simp only [reloadStep]
    repeat' first
      | (solve | exact precut_frame s _ h rfl rfl)
      | (solve | exact precut_empty _ rfl)
      | (solve | apply precut_inactive; simp [PreCutPhase, ok, candidateFault])
      | split
      | dsimp only

theorem precut_publication (s next : State) (actions : List Action) (h : PreCutEmpty s)
    (published : publishActions s actions = some next) : PreCutEmpty next := by
  obtain ⟨b, rfl⟩ := publication_frame s next actions published
  exact precut_frame s _ h rfl rfl

theorem precut_accepted (s : State) (a : Accepted) (h : PreCutEmpty s) : PreCutEmpty (acceptReply s a).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_fault s h)
    | split
    | dsimp only

theorem precut_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload) (h : PreCutEmpty s) :
    PreCutEmpty (completion s id principal p).state := by
  unfold completion
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_publication s _ _ h (by assumption))
    | split
    | dsimp only

theorem precut_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat)
    (empty : Bool) (h : PreCutEmpty s) : PreCutEmpty (presentedReply s token commit count empty).state := by
  unfold presentedReply
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_fault s h)
    | split
    | dsimp only
  rename_i next published
  obtain ⟨b, rfl⟩ := publication_frame s next _ published
  exact precut_frame s _ h rfl rfl

theorem precut_ack (s : State) (publication : Publication) (h : PreCutEmpty s) : PreCutEmpty (ack s publication).state := by
  unfold ack
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_begin s _ _ _ h)
    | split
    | dsimp only

theorem precut_copy (s : State) (id : OriginId) (h : PreCutEmpty s) : PreCutEmpty (requestCopy s id).state := by
  unfold requestCopy
  repeat' first | (solve | exact precut_frame s _ h rfl rfl) | split | dsimp only

theorem precut_copied (s : State) (c : Copy) (h : PreCutEmpty s) : PreCutEmpty (copied s c).state := by
  unfold copied
  repeat' first | (solve | exact precut_frame s _ h rfl rfl) | split | dsimp only

theorem precut_invalidate (s : State) (h : PreCutEmpty s) : PreCutEmpty (invalidateCut s) := by
  unfold invalidateCut
  split
  · exact h
  · exact precut_empty _ rfl

theorem precut_message_drainObserver (s : State) (binding : Binding) (grant : Grant) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.drainObserver binding grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_invalidate _ (precut_begin s _ _ _ h))
    | (solve | exact precut_begin s _ _ _ h)
    | split
    | dsimp only

theorem precut_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.input binding bytes grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_invalidate _ (precut_begin s _ _ _ h))
    | (solve | exact precut_begin s _ _ _ h)
    | split
    | dsimp only

theorem precut_message_rejected (s : State) (token : Token) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.rejected token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_reload s _ h)
    | split
    | dsimp only

theorem precut_message_accepted (s : State) (reply : Accepted) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.accepted reply)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_accepted s _ h)
    | split
    | dsimp only

theorem precut_message_trapped (s : State) (token : Token) (failure : CallFailure) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.trapped token failure)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_reload s _ h)
    | (solve | exact precut_fault s h)
    | split
    | dsimp only

theorem precut_message_presentationFailed (s : State) (publication : Publication) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.presentationFailed publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_begin s _ _ _ h)
    | (solve | exact precut_fault s h)
    | split
    | dsimp only

theorem precut_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.remountPrepared token generation buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_fault s h)
    | split
    | dsimp only

theorem precut_message_hostAck (s : State) (publication : Publication) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.hostAck publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_ack s _ h)
    | split
    | dsimp only

theorem precut_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.presented token commit count observerQueueEmpty)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_presented s _ _ _ _ h)
    | split
    | dsimp only

theorem precut_message_requestCopy (s : State) (origin : OriginId) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.requestCopy origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_copy s _ h)
    | split
    | dsimp only

theorem precut_message_copied (s : State) (copy : Copy) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.copied copy)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_copied s _ h)
    | split
    | dsimp only

theorem precut_message_copyFailed (s : State) (token : Token) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.copyFailed token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | split
    | dsimp only

theorem precut_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.completion binding origin principal payload)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_completion s _ _ _ h)
    | split
    | dsimp only

theorem precut_message_requestDelivery (s : State) (origin : OriginId) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.requestDelivery origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_begin s _ _ _ h)
    | split
    | dsimp only

theorem precut_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.delivered token origin commit)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | split
    | dsimp only

theorem precut_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.observeHost binding idle transient)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | split
    | dsimp only

theorem precut_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | split
    | dsimp only

theorem precut_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.dispatchUnknown binding origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_publication s _ _ h (by assumption))
    | split
    | dsimp only

theorem precut_message_remounted (s : State) (token : Token) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.remounted token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact precut_frame s _ h rfl rfl)
    | (solve | exact precut_empty _ rfl)
    | (solve | exact precut_begin s _ _ _ h)
    | split
    | dsimp only

theorem precut_message_typedPlan (s : State) (bytes : ByteArray) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.typedPlan bytes)).state := by
  simp only [prepare]
  exact precut_reload s _ h

theorem precut_message_abortCandidate (s : State) (candidate : Nat) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.abortCandidate candidate)).state := by
  simp only [prepare]
  exact precut_reload s _ h

theorem precut_message_offer (s : State) (candidate : Candidate) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.offer candidate)).state := by
  simp only [prepare]
  exact precut_reload s _ h

theorem precut_message_loaded (s : State) (token : Token) (effects : List Command) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.loaded token effects)).state := by
  simp only [prepare]
  exact precut_reload s _ h

theorem precut_message_turnEnd (s : State)  (h : PreCutEmpty s) : PreCutEmpty (prepare s (.turnEnd)).state := by
  simp only [prepare]
  exact precut_reload s _ h

theorem precut_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.checkpoint token checkpoint)).state := by
  simp only [prepare]
  exact precut_reload s _ h

theorem precut_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)).state := by
  simp only [prepare]
  exact precut_reload s _ h

theorem precut_message_activate (s : State) (candidate : Nat) (buffer : Nat) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.activate candidate buffer)).state := by
  simp only [prepare]
  exact precut_reload s _ h

theorem precut_message_activationAck (s : State) (token : Token) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.activationAck token)).state := by
  simp only [prepare]
  exact precut_reload s _ h

theorem precut_message_revert (s : State) (candidate : Nat) (h : PreCutEmpty s) : PreCutEmpty (prepare s (.revert candidate)).state := by
  simp only [prepare]
  exact precut_reload s _ h

theorem prepare_precut_empty (s : State) (m : Message) (h : PreCutEmpty s) : PreCutEmpty (prepare s m).state := by
  cases m with
  | drainObserver binding grant => exact precut_message_drainObserver s binding grant h
  | input binding bytes grant => exact precut_message_input s binding bytes grant h
  | rejected token => exact precut_message_rejected s token h
  | accepted reply => exact precut_message_accepted s reply h
  | trapped token failure => exact precut_message_trapped s token failure h
  | presentationFailed publication => exact precut_message_presentationFailed s publication h
  | remountPrepared token generation buffer => exact precut_message_remountPrepared s token generation buffer h
  | hostAck publication => exact precut_message_hostAck s publication h
  | presented token commit count observerQueueEmpty => exact precut_message_presented s token commit count observerQueueEmpty h
  | requestCopy origin => exact precut_message_requestCopy s origin h
  | copied copy => exact precut_message_copied s copy h
  | copyFailed token => exact precut_message_copyFailed s token h
  | completion binding origin principal payload => exact precut_message_completion s binding origin principal payload h
  | requestDelivery origin => exact precut_message_requestDelivery s origin h
  | delivered token origin commit => exact precut_message_delivered s token origin commit h
  | observeHost binding idle transient => exact precut_message_observeHost s binding idle transient h
  | composition binding node incarnation sequence started => exact precut_message_composition s binding node incarnation sequence started h
  | dispatchUnknown binding origin => exact precut_message_dispatchUnknown s binding origin h
  | remounted token => exact precut_message_remounted s token h
  | typedPlan bytes => exact precut_message_typedPlan s bytes h
  | abortCandidate candidate => exact precut_message_abortCandidate s candidate h
  | offer candidate => exact precut_message_offer s candidate h
  | loaded token effects => exact precut_message_loaded s token effects h
  | turnEnd => exact precut_message_turnEnd s h
  | checkpoint token checkpoint => exact precut_message_checkpoint s token checkpoint h
  | validate token receipts dispositions rebuildCommands buffer claim => exact precut_message_validate s token receipts dispositions rebuildCommands buffer claim h
  | activate candidate buffer => exact precut_message_activate s candidate buffer h
  | activationAck token => exact precut_message_activationAck s token h
  | revert candidate => exact precut_message_revert s candidate h

theorem precut_finalized (s : State) (r : Result) (h : PreCutEmpty r.state) : PreCutEmpty (withRetirements s r).state := h

theorem precut_admitted (s : State) (r : Result) (old : PreCutEmpty s) (h : PreCutEmpty r.state) :
    PreCutEmpty (admitProposal s r).state := by
  unfold admitProposal
  dsimp only
  split
  · exact precut_finalized s r h
  · exact precut_finalized s _ (precut_fault s old)

theorem step_precut_empty (s : State) (m : Message) (h : PreCutEmpty s) : PreCutEmpty (step s m).state := by
  unfold step
  dsimp only
  split
  · exact h
  · exact precut_admitted s _ h (prepare_precut_empty s m h)

theorem trace_precut_empty (s : State) (messages : List Message) (h : PreCutEmpty s) : PreCutEmpty (trace s messages) := by
  induction messages generalizing s with
  | nil => exact h
  | cons m rest ih => exact ih _ (step_precut_empty s m h)

theorem bootstrap_precut_empty (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) (messages : List Message) :
    PreCutEmpty (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) :=
  trace_precut_empty _ messages (precut_empty _ rfl)

end LakeportSession.Supervisor.ActivationSafety
