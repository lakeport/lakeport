import LakeportSession.Supervisor.ActivationAdequacy
namespace LakeportSession.Supervisor.ActivationSafety
set_option autoImplicit false

/-- Metadata compatibility derived from admission, not a compiled-code/schema
conformance claim. Full instance identity differs from retained old authority. -/
def SeedFact (r : Reload) : Prop :=
  r.candidate.instanceId ≠ r.oldBinding.instanceId ∧
  r.candidate.artifact.schema = r.oldArtifact.schema ∧ r.candidate.artifact.abi = r.oldArtifact.abi

def CandidateSeed (s : State) : Prop := ∀ r, s.reload = some r → SeedFact r

theorem seed_frame (s next : State) (h : CandidateSeed s) (reload : next.reload = s.reload) : CandidateSeed next := by
  intro r present
  exact h r (reload.symm.trans present)

theorem seed_empty (s : State) (empty : s.reload = none) : CandidateSeed s := by
  intro r present
  rw [empty] at present
  cases present

theorem seed_replace (s next : State) (h : CandidateSeed s) (old fresh : Reload)
    (previous : s.reload = some old) (installed : next.reload = some fresh)
    (same : SeedFact old → SeedFact fresh) : CandidateSeed next := by
  intro r present
  have equal : fresh = r := Option.some.inj (installed.symm.trans present)
  subst r
  exact same (h old previous)

theorem seed_fault (s : State) (h : CandidateSeed s) : CandidateSeed (fault s).state := by
  unfold fault
  dsimp only
  cases published : publishActions s (s.awaiting.toList.flatMap Publication.origins |>.filterMap
      (fun id => if s.broker.handedOut.contains id then none else some (.withdraw id))) with
  | none =>
    cases phase : paused s <;> simp only [Bool.false_eq_true, ↓reduceIte]
    · exact seed_empty _ rfl
    · exact seed_frame s _ h rfl
  | some next =>
    cases phase : paused s <;> simp only [Bool.false_eq_true, ↓reduceIte]
    · exact seed_empty _ rfl
    · exact seed_frame s _ h rfl

theorem byte_bne_false_eq (a b : ByteArray) (same : (a != b) = false) : a = b := by
  apply ByteArray.ext
  change (!(a.data == b.data)) = false at same
  have yes : (a.data == b.data) = true := by
    cases found : (a.data == b.data) with
    | false => rw [found] at same; cases same
    | true => rfl
  simpa only [beq_iff_eq] using yes

theorem seed_offer (s : State) (c : Candidate) (h : CandidateSeed s) : CandidateSeed (reloadStep s (.offer c)).state := by
  simp only [reloadStep]
  repeat' first | (solve | exact seed_frame s _ h rfl) | split | dsimp only
  intro r present
  cases Option.some.inj present
  simp_all [SeedFact]
  constructor <;> apply byte_bne_false_eq <;> simp_all

theorem seed_turnEnd (s : State) (h : CandidateSeed s) : CandidateSeed (reloadStep s .turnEnd).state := by
  simp only [reloadStep]
  repeat' first | (solve | exact seed_frame s _ h rfl) | split | dsimp only
  rename_i old present ready xgrant grant found
  exact seed_replace s _ h old {old with cut := some ⟨s.nextNonce, s.binding, old.candidate.id, watermark s, openOrigins s⟩}
    present rfl (fun fact => fact)

theorem seed_checkpoint (s : State) (token : Token) (cp : Checkpoint) (h : CandidateSeed s) :
    CandidateSeed (reloadStep s (.checkpoint token cp)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | split
    | dsimp only
  rename_i old present xcut cut found noBarred allowed xgrant grant grantPresent
  exact seed_replace s _ h old {old with checkpoint := some cp} present rfl (fun fact => fact)

theorem seed_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition)
    (commands : List Command) (buffer : Nat) (claim : RebuildClaim) (h : CandidateSeed s) :
    CandidateSeed (reloadStep s (.validate token receipts dispositions commands buffer claim)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | split
    | dsimp only
  rename_i old present allowed empty
  exact seed_replace s _ h old {old with dispositions := dispositions, patchBuffer := some buffer, rebuildClaim := some claim}
    present rfl (fun fact => fact)

theorem seed_reload (s : State) (m : Message) (h : CandidateSeed s) : CandidateSeed (reloadStep s m).state := by
  cases m with
  | offer c => exact seed_offer s c h
  | turnEnd => exact seed_turnEnd s h
  | checkpoint token cp => exact seed_checkpoint s token cp h
  | validate token receipts dispositions commands buffer claim => exact seed_validate s token receipts dispositions commands buffer claim h
  | _ =>
    simp only [reloadStep]
    repeat' first
      | (solve | exact seed_frame s _ h rfl)
      | (solve | exact seed_empty _ rfl)
      | split
      | dsimp only

theorem seed_begin (s : State) (purpose : Purpose) (bytes : ByteArray) (g : Grant) (h : CandidateSeed s) :
    CandidateSeed (beginCall s purpose bytes g).state := by
  unfold beginCall
  repeat' first | (solve | exact seed_frame s _ h rfl) | split | dsimp only

theorem seed_publication (s next : State) (actions : List Action) (h : CandidateSeed s)
    (published : publishActions s actions = some next) : CandidateSeed next := by
  obtain ⟨b, rfl⟩ := publication_frame s next actions published
  exact seed_frame s _ h rfl

theorem seed_accepted (s : State) (a : Accepted) (h : CandidateSeed s) : CandidateSeed (acceptReply s a).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_fault s h)
    | split
    | dsimp only

theorem seed_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload) (h : CandidateSeed s) :
    CandidateSeed (completion s id principal p).state := by
  unfold completion
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_publication s _ _ h (by assumption))
    | split
    | dsimp only

theorem seed_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat)
    (empty : Bool) (h : CandidateSeed s) : CandidateSeed (presentedReply s token commit count empty).state := by
  unfold presentedReply
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_fault s h)
    | split
    | dsimp only
  rename_i next published
  obtain ⟨b, rfl⟩ := publication_frame s next _ published
  exact seed_frame s _ h rfl

theorem seed_ack (s : State) (publication : Publication) (h : CandidateSeed s) : CandidateSeed (ack s publication).state := by
  unfold ack
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_begin s _ _ _ h)
    | split
    | dsimp only

theorem seed_copy (s : State) (id : OriginId) (h : CandidateSeed s) : CandidateSeed (requestCopy s id).state := by
  unfold requestCopy
  repeat' first | (solve | exact seed_frame s _ h rfl) | split | dsimp only

theorem seed_copied (s : State) (c : Copy) (h : CandidateSeed s) : CandidateSeed (copied s c).state := by
  unfold copied
  repeat' first | (solve | exact seed_frame s _ h rfl) | split | dsimp only

theorem seed_invalidate (s : State) (h : CandidateSeed s) : CandidateSeed (invalidateCut s) := by
  unfold invalidateCut
  split
  · exact h
  · exact seed_empty _ rfl

theorem seed_message_drainObserver (s : State) (binding : Binding) (grant : Grant) (h : CandidateSeed s) : CandidateSeed (prepare s (.drainObserver binding grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_invalidate _ (seed_begin s _ _ _ h))
    | (solve | exact seed_begin s _ _ _ h)
    | split
    | dsimp only

theorem seed_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) (h : CandidateSeed s) : CandidateSeed (prepare s (.input binding bytes grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_invalidate _ (seed_begin s _ _ _ h))
    | (solve | exact seed_begin s _ _ _ h)
    | split
    | dsimp only

theorem seed_message_rejected (s : State) (token : Token) (h : CandidateSeed s) : CandidateSeed (prepare s (.rejected token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_reload s _ h)
    | split
    | dsimp only

theorem seed_message_accepted (s : State) (reply : Accepted) (h : CandidateSeed s) : CandidateSeed (prepare s (.accepted reply)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_accepted s _ h)
    | split
    | dsimp only

theorem seed_message_trapped (s : State) (token : Token) (failure : CallFailure) (h : CandidateSeed s) : CandidateSeed (prepare s (.trapped token failure)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_reload s _ h)
    | (solve | exact seed_fault s h)
    | split
    | dsimp only

theorem seed_message_presentationFailed (s : State) (publication : Publication) (h : CandidateSeed s) : CandidateSeed (prepare s (.presentationFailed publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_begin s _ _ _ h)
    | (solve | exact seed_fault s h)
    | split
    | dsimp only

theorem seed_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) (h : CandidateSeed s) : CandidateSeed (prepare s (.remountPrepared token generation buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_fault s h)
    | split
    | dsimp only

theorem seed_message_hostAck (s : State) (publication : Publication) (h : CandidateSeed s) : CandidateSeed (prepare s (.hostAck publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_ack s _ h)
    | split
    | dsimp only

theorem seed_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) (h : CandidateSeed s) : CandidateSeed (prepare s (.presented token commit count observerQueueEmpty)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_presented s _ _ _ _ h)
    | split
    | dsimp only

theorem seed_message_requestCopy (s : State) (origin : OriginId) (h : CandidateSeed s) : CandidateSeed (prepare s (.requestCopy origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_copy s _ h)
    | split
    | dsimp only

theorem seed_message_copied (s : State) (copy : Copy) (h : CandidateSeed s) : CandidateSeed (prepare s (.copied copy)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_copied s _ h)
    | split
    | dsimp only

theorem seed_message_copyFailed (s : State) (token : Token) (h : CandidateSeed s) : CandidateSeed (prepare s (.copyFailed token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | split
    | dsimp only

theorem seed_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) (h : CandidateSeed s) : CandidateSeed (prepare s (.completion binding origin principal payload)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_completion s _ _ _ h)
    | split
    | dsimp only

theorem seed_message_requestDelivery (s : State) (origin : OriginId) (h : CandidateSeed s) : CandidateSeed (prepare s (.requestDelivery origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_begin s _ _ _ h)
    | split
    | dsimp only

theorem seed_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) (h : CandidateSeed s) : CandidateSeed (prepare s (.delivered token origin commit)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | split
    | dsimp only

theorem seed_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) (h : CandidateSeed s) : CandidateSeed (prepare s (.observeHost binding idle transient)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | split
    | dsimp only

theorem seed_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) (h : CandidateSeed s) : CandidateSeed (prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | split
    | dsimp only

theorem seed_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) (h : CandidateSeed s) : CandidateSeed (prepare s (.dispatchUnknown binding origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_publication s _ _ h (by assumption))
    | split
    | dsimp only

theorem seed_message_remounted (s : State) (token : Token) (h : CandidateSeed s) : CandidateSeed (prepare s (.remounted token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact seed_frame s _ h rfl)
    | (solve | exact seed_empty _ rfl)
    | (solve | exact seed_begin s _ _ _ h)
    | split
    | dsimp only

theorem seed_message_typedPlan (s : State) (bytes : ByteArray) (h : CandidateSeed s) : CandidateSeed (prepare s (.typedPlan bytes)).state := by
  simp only [prepare]
  exact seed_reload s _ h

theorem seed_message_abortCandidate (s : State) (candidate : Nat) (h : CandidateSeed s) : CandidateSeed (prepare s (.abortCandidate candidate)).state := by
  simp only [prepare]
  exact seed_reload s _ h

theorem seed_message_offer (s : State) (candidate : Candidate) (h : CandidateSeed s) : CandidateSeed (prepare s (.offer candidate)).state := by
  simp only [prepare]
  exact seed_reload s _ h

theorem seed_message_loaded (s : State) (token : Token) (effects : List Command) (h : CandidateSeed s) : CandidateSeed (prepare s (.loaded token effects)).state := by
  simp only [prepare]
  exact seed_reload s _ h

theorem seed_message_turnEnd (s : State)  (h : CandidateSeed s) : CandidateSeed (prepare s (.turnEnd)).state := by
  simp only [prepare]
  exact seed_reload s _ h

theorem seed_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) (h : CandidateSeed s) : CandidateSeed (prepare s (.checkpoint token checkpoint)).state := by
  simp only [prepare]
  exact seed_reload s _ h

theorem seed_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) (h : CandidateSeed s) : CandidateSeed (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)).state := by
  simp only [prepare]
  exact seed_reload s _ h

theorem seed_message_activate (s : State) (candidate : Nat) (buffer : Nat) (h : CandidateSeed s) : CandidateSeed (prepare s (.activate candidate buffer)).state := by
  simp only [prepare]
  exact seed_reload s _ h

theorem seed_message_activationAck (s : State) (token : Token) (h : CandidateSeed s) : CandidateSeed (prepare s (.activationAck token)).state := by
  simp only [prepare]
  exact seed_reload s _ h

theorem seed_message_revert (s : State) (candidate : Nat) (h : CandidateSeed s) : CandidateSeed (prepare s (.revert candidate)).state := by
  simp only [prepare]
  exact seed_reload s _ h

theorem prepare_candidate_seed (s : State) (m : Message) (h : CandidateSeed s) : CandidateSeed (prepare s m).state := by
  cases m with
  | drainObserver binding grant => exact seed_message_drainObserver s binding grant h
  | input binding bytes grant => exact seed_message_input s binding bytes grant h
  | rejected token => exact seed_message_rejected s token h
  | accepted reply => exact seed_message_accepted s reply h
  | trapped token failure => exact seed_message_trapped s token failure h
  | presentationFailed publication => exact seed_message_presentationFailed s publication h
  | remountPrepared token generation buffer => exact seed_message_remountPrepared s token generation buffer h
  | hostAck publication => exact seed_message_hostAck s publication h
  | presented token commit count observerQueueEmpty => exact seed_message_presented s token commit count observerQueueEmpty h
  | requestCopy origin => exact seed_message_requestCopy s origin h
  | copied copy => exact seed_message_copied s copy h
  | copyFailed token => exact seed_message_copyFailed s token h
  | completion binding origin principal payload => exact seed_message_completion s binding origin principal payload h
  | requestDelivery origin => exact seed_message_requestDelivery s origin h
  | delivered token origin commit => exact seed_message_delivered s token origin commit h
  | observeHost binding idle transient => exact seed_message_observeHost s binding idle transient h
  | composition binding node incarnation sequence started => exact seed_message_composition s binding node incarnation sequence started h
  | dispatchUnknown binding origin => exact seed_message_dispatchUnknown s binding origin h
  | remounted token => exact seed_message_remounted s token h
  | typedPlan bytes => exact seed_message_typedPlan s bytes h
  | abortCandidate candidate => exact seed_message_abortCandidate s candidate h
  | offer candidate => exact seed_message_offer s candidate h
  | loaded token effects => exact seed_message_loaded s token effects h
  | turnEnd => exact seed_message_turnEnd s h
  | checkpoint token checkpoint => exact seed_message_checkpoint s token checkpoint h
  | validate token receipts dispositions rebuildCommands buffer claim => exact seed_message_validate s token receipts dispositions rebuildCommands buffer claim h
  | activate candidate buffer => exact seed_message_activate s candidate buffer h
  | activationAck token => exact seed_message_activationAck s token h
  | revert candidate => exact seed_message_revert s candidate h

theorem seed_finalized (s : State) (r : Result) (h : CandidateSeed r.state) : CandidateSeed (withRetirements s r).state := h

theorem seed_admitted (s : State) (r : Result) (old : CandidateSeed s) (h : CandidateSeed r.state) :
    CandidateSeed (admitProposal s r).state := by
  unfold admitProposal
  dsimp only
  split
  · exact seed_finalized s r h
  · exact seed_finalized s _ (seed_fault s old)

theorem step_candidate_seed (s : State) (m : Message) (h : CandidateSeed s) : CandidateSeed (step s m).state := by
  unfold step
  dsimp only
  split
  · exact h
  · exact seed_admitted s _ h (prepare_candidate_seed s m h)

theorem trace_candidate_seed (s : State) (messages : List Message) (h : CandidateSeed s) : CandidateSeed (trace s messages) := by
  induction messages generalizing s with
  | nil => exact h
  | cons m rest ih => exact ih _ (step_candidate_seed s m h)

theorem bootstrap_candidate_seed (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) (messages : List Message) :
    CandidateSeed (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) :=
  trace_candidate_seed _ messages (seed_empty _ rfl)

end LakeportSession.Supervisor.ActivationSafety
