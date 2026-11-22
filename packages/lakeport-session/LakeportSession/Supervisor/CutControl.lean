import LakeportSession.Supervisor.CandidateSeed
import LakeportSession.Supervisor.CallProgress
namespace LakeportSession.Supervisor.ActivationSafety
set_option autoImplicit false

/-- Post-cut phases before the authority switch. The cut-defining checkpoint
call occurs when the previous phase is loaded, outside this source predicate. -/
def CutPhase (s : State) : Prop := s.phase = .cut ∨ s.phase = .checkpointed ∨ s.phase = .validated

def CutQuiescent (s : State) : Prop := CutPhase s → s.awaiting = none ∧ s.remountBarrier = false

theorem quiet_frame (s next : State) (h : CutQuiescent s)
    (phase : next.phase = s.phase) (awaiting : next.awaiting = s.awaiting)
    (barrier : next.remountBarrier = s.remountBarrier) : CutQuiescent next := by
  intro active
  obtain ⟨aw, bar⟩ := h (by simpa only [CutPhase, phase] using active)
  exact ⟨awaiting.trans aw, barrier.trans bar⟩

theorem quiet_clear (s : State) (awaiting : s.awaiting = none) (barrier : s.remountBarrier = false) : CutQuiescent s :=
  fun _ => ⟨awaiting, barrier⟩

theorem quiet_inactive (s : State) (inactive : ¬CutPhase s) : CutQuiescent s := by
  intro active
  exact False.elim (inactive active)

theorem fault_not_cut (s : State) : ¬CutPhase (fault s).state := by
  cases phase : paused s with
  | false =>
    unfold fault
    dsimp only
    cases published : publishActions s (s.awaiting.toList.flatMap Publication.origins |>.filterMap
      (fun id => if s.broker.handedOut.contains id then none else some (.withdraw id))) <;>
      simp [CutPhase, phase]
  | true =>
    have before : s.phase = .activePendingPatch := by simpa [paused] using phase
    unfold fault
    dsimp only
    cases published : publishActions s (s.awaiting.toList.flatMap Publication.origins |>.filterMap
      (fun id => if s.broker.handedOut.contains id then none else some (.withdraw id))) <;>
      simp [CutPhase, phase, before]

theorem quiet_fault (s : State) : CutQuiescent (fault s).state := quiet_inactive _ (fault_not_cut s)

theorem reply_phase_not_cut (s : State) :
    ¬((if s.phase == .offered || s.phase == .loaded then s.phase else .serving) = Phase.cut ∨
      (if s.phase == .offered || s.phase == .loaded then s.phase else .serving) = Phase.checkpointed ∨
      (if s.phase == .offered || s.phase == .loaded then s.phase else .serving) = Phase.validated) := by
  cases found : s.phase <;> simp

theorem retained_phase_not_cut (s : State) (allowed : (s.phase == .offered || s.phase == .loaded) = true) : ¬CutPhase s := by
  cases found : s.phase <;> simp [CutPhase, found] at allowed ⊢

theorem serving_not_cut : ¬(Phase.serving = .cut ∨ Phase.serving = .checkpointed ∨ Phase.serving = .validated) := by decide

theorem accepted_cut_cases (s : State) (a : Accepted) :
    (acceptReply s a).state = s ∨ ¬CutPhase (acceptReply s a).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr (fault_not_cut s))
    | (solve | exact Or.inr (reply_phase_not_cut s))
    | (solve | exact Or.inr serving_not_cut)
    | (solve | exact Or.inr (retained_phase_not_cut s (by assumption)))
    | split
    | dsimp only

theorem quiet_accepted (s : State) (a : Accepted) (h : CutQuiescent s) : CutQuiescent (acceptReply s a).state := by
  rcases accepted_cut_cases s a with unchanged | inactive
  · rw [unchanged]; exact h
  · exact quiet_inactive _ inactive

theorem quiet_begin (s : State) (purpose : Purpose) (bytes : ByteArray) (g : Grant) (h : CutQuiescent s) :
    CutQuiescent (beginCall s purpose bytes g).state := by
  unfold beginCall
  repeat' first | (solve | exact quiet_frame s _ h rfl rfl rfl) | split | dsimp only

theorem quiet_turnEnd (s : State) (h : CutQuiescent s) : CutQuiescent (reloadStep s .turnEnd).state := by
  simp only [reloadStep]
  repeat' first | (solve | exact quiet_frame s _ h rfl rfl rfl) | split | dsimp only
  have noAwait : s.awaiting = none := by simp_all [idle]
  have noBarrier : s.remountBarrier = false := by simp_all [idle]
  exact quiet_clear _ noAwait noBarrier

theorem quiet_checkpoint (s : State) (token : Token) (cp : Checkpoint) (h : CutQuiescent s) :
    CutQuiescent (reloadStep s (.checkpoint token cp)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | apply quiet_inactive; simp [CutPhase, candidateFault])
    | split
    | dsimp only
  have before : s.phase = .cut := by simp_all
  intro active
  exact h (Or.inl before)

theorem quiet_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition)
    (commands : List Command) (buffer : Nat) (claim : RebuildClaim) (h : CutQuiescent s) :
    CutQuiescent (reloadStep s (.validate token receipts dispositions commands buffer claim)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | apply quiet_inactive; simp [CutPhase, candidateFault])
    | split
    | dsimp only
  have before : s.phase = .checkpointed := by simp_all
  intro active
  exact h (Or.inr (Or.inl before))

theorem quiet_reload (s : State) (m : Message) (h : CutQuiescent s) : CutQuiescent (reloadStep s m).state := by
  cases m with
  | turnEnd => exact quiet_turnEnd s h
  | checkpoint token cp => exact quiet_checkpoint s token cp h
  | validate token receipts dispositions commands buffer claim => exact quiet_validate s token receipts dispositions commands buffer claim h
  | _ =>
    simp only [reloadStep]
    repeat' first
      | (solve | exact quiet_frame s _ h rfl rfl rfl)
      | (solve | apply quiet_inactive; simp [CutPhase, ok, candidateFault])
      | split
      | dsimp only

theorem quiet_publication (s next : State) (actions : List Action) (h : CutQuiescent s)
    (published : publishActions s actions = some next) : CutQuiescent next := by
  obtain ⟨b, rfl⟩ := publication_frame s next actions published
  exact quiet_frame s _ h rfl rfl rfl

theorem quiet_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload) (h : CutQuiescent s) :
    CutQuiescent (completion s id principal p).state := by
  unfold completion
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_publication s _ _ h (by assumption))
    | split
    | dsimp only

theorem quiet_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat)
    (empty : Bool) (h : CutQuiescent s) : CutQuiescent (presentedReply s token commit count empty).state := by
  unfold presentedReply
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_fault s)
    | (solve | exact quiet_clear _ rfl rfl)
    | split
    | dsimp only

theorem quiet_ack (s : State) (publication : Publication) (h : CutQuiescent s) : CutQuiescent (ack s publication).state := by
  unfold ack
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_begin s _ _ _ h)
    | split
    | dsimp only

theorem quiet_copy (s : State) (id : OriginId) (h : CutQuiescent s) : CutQuiescent (requestCopy s id).state := by
  unfold requestCopy
  repeat' first | (solve | exact quiet_frame s _ h rfl rfl rfl) | split | dsimp only

theorem quiet_copied (s : State) (c : Copy) (h : CutQuiescent s) : CutQuiescent (copied s c).state := by
  unfold copied
  repeat' first | (solve | exact quiet_frame s _ h rfl rfl rfl) | split | dsimp only

theorem quiet_invalidate (s : State) (h : CutQuiescent s) : CutQuiescent (invalidateCut s) := by
  unfold invalidateCut
  split
  · exact h
  · exact quiet_inactive _ serving_not_cut

theorem quiet_message_drainObserver (s : State) (binding : Binding) (grant : Grant) (h : CutQuiescent s) : CutQuiescent (prepare s (.drainObserver binding grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | (solve | exact quiet_invalidate _ (quiet_begin s _ _ _ h))
    | (solve | exact quiet_begin s _ _ _ h)
    | split
    | dsimp only

theorem quiet_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) (h : CutQuiescent s) : CutQuiescent (prepare s (.input binding bytes grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | (solve | exact quiet_invalidate _ (quiet_begin s _ _ _ h))
    | (solve | exact quiet_begin s _ _ _ h)
    | split
    | dsimp only

theorem quiet_message_rejected (s : State) (token : Token) (h : CutQuiescent s) : CutQuiescent (prepare s (.rejected token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | (solve | exact quiet_reload s _ h)
    | split
    | dsimp only

theorem quiet_message_accepted (s : State) (reply : Accepted) (h : CutQuiescent s) : CutQuiescent (prepare s (.accepted reply)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | (solve | exact quiet_accepted s _ h)
    | split
    | dsimp only

theorem quiet_message_trapped (s : State) (token : Token) (failure : CallFailure) (h : CutQuiescent s) : CutQuiescent (prepare s (.trapped token failure)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | (solve | exact quiet_reload s _ h)
    | (solve | exact quiet_fault s)
    | split
    | dsimp only

theorem quiet_message_presentationFailed (s : State) (publication : Publication) (h : CutQuiescent s) : CutQuiescent (prepare s (.presentationFailed publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | (solve | exact quiet_begin s _ _ _ h)
    | (solve | exact quiet_fault s)
    | split
    | dsimp only

theorem quiet_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) (h : CutQuiescent s) : CutQuiescent (prepare s (.remountPrepared token generation buffer)).state := by
  by_cases active : CutPhase s
  · have noAwait := (h active).1
    simp only [prepare, noAwait]
    split
    · exact h
    · exact quiet_fault s
  · simp only [prepare]
    repeat' first
      | (solve | exact quiet_inactive _ active)
      | (solve | exact quiet_fault s)
      | split
      | dsimp only

theorem quiet_message_hostAck (s : State) (publication : Publication) (h : CutQuiescent s) : CutQuiescent (prepare s (.hostAck publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | (solve | exact quiet_ack s _ h)
    | split
    | dsimp only

theorem quiet_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) (h : CutQuiescent s) : CutQuiescent (prepare s (.presented token commit count observerQueueEmpty)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | (solve | exact quiet_presented s _ _ _ _ h)
    | split
    | dsimp only

theorem quiet_message_requestCopy (s : State) (origin : OriginId) (h : CutQuiescent s) : CutQuiescent (prepare s (.requestCopy origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | (solve | exact quiet_copy s _ h)
    | split
    | dsimp only

theorem quiet_message_copied (s : State) (copy : Copy) (h : CutQuiescent s) : CutQuiescent (prepare s (.copied copy)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | (solve | exact quiet_copied s _ h)
    | split
    | dsimp only

theorem quiet_message_copyFailed (s : State) (token : Token) (h : CutQuiescent s) : CutQuiescent (prepare s (.copyFailed token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | split
    | dsimp only

theorem quiet_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) (h : CutQuiescent s) : CutQuiescent (prepare s (.completion binding origin principal payload)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | (solve | exact quiet_completion s _ _ _ h)
    | split
    | dsimp only

theorem quiet_message_requestDelivery (s : State) (origin : OriginId) (h : CutQuiescent s) : CutQuiescent (prepare s (.requestDelivery origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | (solve | exact quiet_begin s _ _ _ h)
    | split
    | dsimp only

theorem quiet_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) (h : CutQuiescent s) : CutQuiescent (prepare s (.delivered token origin commit)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | split
    | dsimp only

theorem quiet_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) (h : CutQuiescent s) : CutQuiescent (prepare s (.observeHost binding idle transient)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | split
    | dsimp only

theorem quiet_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) (h : CutQuiescent s) : CutQuiescent (prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | split
    | dsimp only

theorem quiet_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) (h : CutQuiescent s) : CutQuiescent (prepare s (.dispatchUnknown binding origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | (solve | exact quiet_publication s _ _ h (by assumption))
    | split
    | dsimp only

theorem quiet_message_remounted (s : State) (token : Token) (h : CutQuiescent s) : CutQuiescent (prepare s (.remounted token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact quiet_frame s _ h rfl rfl rfl)
    | (solve | exact quiet_inactive _ serving_not_cut)
    | (solve | exact quiet_begin s _ _ _ h)
    | split
    | dsimp only

theorem quiet_message_typedPlan (s : State) (bytes : ByteArray) (h : CutQuiescent s) : CutQuiescent (prepare s (.typedPlan bytes)).state := by
  simp only [prepare]
  exact quiet_reload s _ h

theorem quiet_message_abortCandidate (s : State) (candidate : Nat) (h : CutQuiescent s) : CutQuiescent (prepare s (.abortCandidate candidate)).state := by
  simp only [prepare]
  exact quiet_reload s _ h

theorem quiet_message_offer (s : State) (candidate : Candidate) (h : CutQuiescent s) : CutQuiescent (prepare s (.offer candidate)).state := by
  simp only [prepare]
  exact quiet_reload s _ h

theorem quiet_message_loaded (s : State) (token : Token) (effects : List Command) (h : CutQuiescent s) : CutQuiescent (prepare s (.loaded token effects)).state := by
  simp only [prepare]
  exact quiet_reload s _ h

theorem quiet_message_turnEnd (s : State)  (h : CutQuiescent s) : CutQuiescent (prepare s (.turnEnd)).state := by
  simp only [prepare]
  exact quiet_reload s _ h

theorem quiet_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) (h : CutQuiescent s) : CutQuiescent (prepare s (.checkpoint token checkpoint)).state := by
  simp only [prepare]
  exact quiet_reload s _ h

theorem quiet_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) (h : CutQuiescent s) : CutQuiescent (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)).state := by
  simp only [prepare]
  exact quiet_reload s _ h

theorem quiet_message_activate (s : State) (candidate : Nat) (buffer : Nat) (h : CutQuiescent s) : CutQuiescent (prepare s (.activate candidate buffer)).state := by
  simp only [prepare]
  exact quiet_reload s _ h

theorem quiet_message_activationAck (s : State) (token : Token) (h : CutQuiescent s) : CutQuiescent (prepare s (.activationAck token)).state := by
  simp only [prepare]
  exact quiet_reload s _ h

theorem quiet_message_revert (s : State) (candidate : Nat) (h : CutQuiescent s) : CutQuiescent (prepare s (.revert candidate)).state := by
  simp only [prepare]
  exact quiet_reload s _ h

theorem prepare_cut_quiet (s : State) (m : Message) (h : CutQuiescent s) : CutQuiescent (prepare s m).state := by
  cases m with
  | drainObserver binding grant => exact quiet_message_drainObserver s binding grant h
  | input binding bytes grant => exact quiet_message_input s binding bytes grant h
  | rejected token => exact quiet_message_rejected s token h
  | accepted reply => exact quiet_message_accepted s reply h
  | trapped token failure => exact quiet_message_trapped s token failure h
  | presentationFailed publication => exact quiet_message_presentationFailed s publication h
  | remountPrepared token generation buffer => exact quiet_message_remountPrepared s token generation buffer h
  | hostAck publication => exact quiet_message_hostAck s publication h
  | presented token commit count observerQueueEmpty => exact quiet_message_presented s token commit count observerQueueEmpty h
  | requestCopy origin => exact quiet_message_requestCopy s origin h
  | copied copy => exact quiet_message_copied s copy h
  | copyFailed token => exact quiet_message_copyFailed s token h
  | completion binding origin principal payload => exact quiet_message_completion s binding origin principal payload h
  | requestDelivery origin => exact quiet_message_requestDelivery s origin h
  | delivered token origin commit => exact quiet_message_delivered s token origin commit h
  | observeHost binding idle transient => exact quiet_message_observeHost s binding idle transient h
  | composition binding node incarnation sequence started => exact quiet_message_composition s binding node incarnation sequence started h
  | dispatchUnknown binding origin => exact quiet_message_dispatchUnknown s binding origin h
  | remounted token => exact quiet_message_remounted s token h
  | typedPlan bytes => exact quiet_message_typedPlan s bytes h
  | abortCandidate candidate => exact quiet_message_abortCandidate s candidate h
  | offer candidate => exact quiet_message_offer s candidate h
  | loaded token effects => exact quiet_message_loaded s token effects h
  | turnEnd => exact quiet_message_turnEnd s h
  | checkpoint token checkpoint => exact quiet_message_checkpoint s token checkpoint h
  | validate token receipts dispositions rebuildCommands buffer claim => exact quiet_message_validate s token receipts dispositions rebuildCommands buffer claim h
  | activate candidate buffer => exact quiet_message_activate s candidate buffer h
  | activationAck token => exact quiet_message_activationAck s token h
  | revert candidate => exact quiet_message_revert s candidate h

theorem quiet_finalized (s : State) (r : Result) (h : CutQuiescent r.state) : CutQuiescent (withRetirements s r).state := h

theorem quiet_admitted (s : State) (r : Result) (h : CutQuiescent r.state) : CutQuiescent (admitProposal s r).state := by
  unfold admitProposal
  dsimp only
  split
  · exact quiet_finalized s r h
  · exact quiet_finalized s _ (quiet_fault s)

theorem step_cut_quiet (s : State) (m : Message) (h : CutQuiescent s) : CutQuiescent (step s m).state := by
  unfold step
  dsimp only
  split
  · exact h
  · exact quiet_admitted s _ (prepare_cut_quiet s m h)

theorem trace_cut_quiet (s : State) (messages : List Message) (h : CutQuiescent s) : CutQuiescent (trace s messages) := by
  induction messages generalizing s with
  | nil => exact h
  | cons m rest ih => exact ih _ (step_cut_quiet s m h)

theorem bootstrap_cut_quiet (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) (messages : List Message) :
    CutQuiescent (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) :=
  trace_cut_quiet _ messages (quiet_inactive _ serving_not_cut)

theorem cut_host_ack_prepared (s : State) (publication : Publication) (h : CutQuiescent s) (active : CutPhase s) :
    prepare s (.hostAck publication) = reject s .stale := by
  have noAwait := (h active).1
  simp [prepare, ack, noAwait]

theorem cut_presentation_failed_prepared (s : State) (publication : Publication) (h : CutQuiescent s) (active : CutPhase s) :
    prepare s (.presentationFailed publication) = reject s .stale := by
  have noAwait := (h active).1
  simp [prepare, noAwait]

theorem cut_remounted_prepared (s : State) (token : Token) (h : CutQuiescent s) (active : CutPhase s) :
    prepare s (.remounted token) = reject s .stale := by
  have noBarrier := (h active).2
  simp [prepare, noBarrier]

theorem stale_step (s : State) (m : Message) (stale : prepare s m = reject s .stale) : step s m = reject s .stale := by
  unfold step
  rw [stale]
  rfl

theorem cut_host_ack_exact_old (s : State) (publication : Publication) (h : CutQuiescent s) (active : CutPhase s) :
    step s (.hostAck publication) = reject s .stale := stale_step s _ (cut_host_ack_prepared s publication h active)

theorem cut_presentation_failed_exact_old (s : State) (publication : Publication) (h : CutQuiescent s) (active : CutPhase s) :
    step s (.presentationFailed publication) = reject s .stale := stale_step s _ (cut_presentation_failed_prepared s publication h active)

theorem cut_remounted_exact_old (s : State) (token : Token) (h : CutQuiescent s) (active : CutPhase s) :
    step s (.remounted token) = reject s .stale := stale_step s _ (cut_remounted_prepared s token h active)

theorem cut_candidate_other (s : State) (r : Reload) (cut : Cut) (identity : CutIdentity s) (seed : CandidateSeed s)
    (present : s.reload = some r) (found : r.cut = some cut) : r.candidate.instanceId ≠ cut.binding.instanceId := by
  rw [(identity.2 r cut present found).1]
  exact (seed r present).1

end LakeportSession.Supervisor.ActivationSafety
