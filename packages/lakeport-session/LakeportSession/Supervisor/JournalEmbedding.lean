import LakeportSession.Supervisor.Proofs
namespace LakeportSession.Supervisor.Reservation
set_option autoImplicit false

/-- Pure preflight agrees with its finite closed instructions. The final step
still uses the sole authoritative frozen interpreter; no history is retained. -/
def Journal (s : State) (r : Result) : Prop := r.state.broker = LakeportSession.run s.broker r.actions

theorem journal_frame (s : State) (r : Result) (hb : r.state.broker = s.broker) (ha : r.actions = []) : Journal s r := by
  unfold Journal
  rw [hb,ha]
  rfl

theorem published_broker (s next : State) (actions : List Action) (h : publishActions s actions = some next) :
    next.broker = LakeportSession.run s.broker actions := by
  unfold publishActions at h
  cases found : batch s.broker actions with
  | none => simp [found] at h
  | some b =>
    simp [found] at h
    subst next
    exact (batch_embedding s.broker actions b found).symm

theorem journal_begin (s : State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) : Journal s (beginCall s purpose bytes grant) := by
  unfold beginCall
  repeat' first | (solve | exact journal_frame s _ rfl rfl) | split | dsimp only

theorem journal_fault (s : State) : Journal s (fault s) := by
  unfold fault
  dsimp only
  split
  · exact journal_frame s _ rfl rfl
  · have embedded := published_broker s _ _ (by assumption)
    exact embedded

theorem journal_accepted (s : State) (a : Accepted) : Journal s (acceptReply s a) := by
  unfold acceptReply
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_fault s)
    | (solve | have embedded := published_broker s _ _ (by assumption); exact embedded)
    | split
    | dsimp only

theorem journal_presented (s : State) (t : Token) (commit : PresentationCommitId) (count : Nat) (ready : Bool) :
    Journal s (presentedReply s t commit count ready) := by
  unfold presentedReply
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_fault s)
    | (solve | have embedded := published_broker s _ _ (by assumption); exact embedded)
    | split
    | dsimp only

theorem journal_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload) : Journal s (completion s id principal p) := by
  unfold completion
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | have embedded := published_broker s _ _ (by assumption); exact embedded)
    | split
    | dsimp only

theorem journal_reload (s : State) (m : Message) : Journal s (reloadStep s m) := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact journal_frame s _ rfl rfl)
      | (solve | have embedded := published_broker s _ _ (by assumption); exact embedded)
      | split
      | dsimp only

theorem journal_ack (s : State) (p : Publication) : Journal s (ack s p) := by
  unfold ack
  repeat' first | (solve | exact journal_frame s _ rfl rfl) | (solve | exact journal_begin s _ _ _) | split | dsimp only

theorem journal_request_copy (s : State) (id : OriginId) : Journal s (requestCopy s id) := by
  unfold requestCopy
  repeat' first | (solve | exact journal_frame s _ rfl rfl) | split | dsimp only

theorem journal_copied (s : State) (c : Copy) : Journal s (copied s c) := by
  unfold copied
  repeat' first | (solve | rfl) | split | dsimp only

theorem journal_invalidate (s : State) (r : Result) (h : Journal s r) :
    Journal s {r with state := invalidateCut r.state} := by
  unfold invalidateCut
  split <;> exact h

theorem journal_delivery_map (s : State) (r : Result) (id : OriginId) (h : Journal s r) :
    Journal s {r with state := {r.state with flight := r.state.flight.map fun f => {f with delivery := some id}}} := h

theorem journal_message_drainObserver (s : State) (binding : Binding) (grant : Grant) : Journal s (prepare s (.drainObserver binding grant)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_begin s _ _ _)
    | (solve | exact journal_invalidate s _ (journal_begin s _ _ _))
    | split
    | dsimp only

theorem journal_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) : Journal s (prepare s (.input binding bytes grant)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_begin s _ _ _)
    | (solve | exact journal_invalidate s _ (journal_begin s _ _ _))
    | split
    | dsimp only

theorem journal_message_rejected (s : State) (token : Token) : Journal s (prepare s (.rejected token)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_reload s _)
    | split
    | dsimp only

theorem journal_message_accepted (s : State) (reply : Accepted) : Journal s (prepare s (.accepted reply)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_accepted s _)
    | split
    | dsimp only

theorem journal_message_trapped (s : State) (token : Token) (failure : CallFailure) : Journal s (prepare s (.trapped token failure)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_reload s _)
    | (solve | exact journal_fault s)
    | split
    | dsimp only

theorem journal_message_presentationFailed (s : State) (publication : Publication) : Journal s (prepare s (.presentationFailed publication)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_fault s)
    | (solve | exact journal_begin s _ _ _)
    | split
    | dsimp only

theorem journal_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) : Journal s (prepare s (.remountPrepared token generation buffer)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_fault s)
    | split
    | dsimp only

theorem journal_message_hostAck (s : State) (publication : Publication) : Journal s (prepare s (.hostAck publication)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_ack s _)
    | split
    | dsimp only

theorem journal_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) : Journal s (prepare s (.presented token commit count observerQueueEmpty)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_presented s _ _ _ _)
    | split
    | dsimp only

theorem journal_message_requestCopy (s : State) (origin : OriginId) : Journal s (prepare s (.requestCopy origin)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_request_copy s _)
    | split
    | dsimp only

theorem journal_message_copied (s : State) (copy : Copy) : Journal s (prepare s (.copied copy)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_copied s _)
    | split
    | dsimp only

theorem journal_message_copyFailed (s : State) (token : Token) : Journal s (prepare s (.copyFailed token)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | split
    | dsimp only

theorem journal_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) : Journal s (prepare s (.completion binding origin principal payload)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_completion s _ _ _)
    | split
    | dsimp only

theorem journal_message_requestDelivery (s : State) (origin : OriginId) : Journal s (prepare s (.requestDelivery origin)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_begin s _ _ _)
    | (solve | exact journal_delivery_map s _ _ (journal_begin s _ _ _))
    | split
    | dsimp only

theorem journal_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) : Journal s (prepare s (.delivered token origin commit)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | split
    | dsimp only

theorem journal_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) : Journal s (prepare s (.observeHost binding idle transient)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | split
    | dsimp only

theorem journal_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) : Journal s (prepare s (.composition binding node incarnation sequence started)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | split
    | dsimp only

theorem journal_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) : Journal s (prepare s (.dispatchUnknown binding origin)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | split
    | dsimp only
  all_goals
    have embedded := published_broker s _ _ (by assumption)
    exact embedded

theorem journal_message_remounted (s : State) (token : Token) : Journal s (prepare s (.remounted token)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_begin s _ _ _)
    | split
    | dsimp only

theorem journal_message_typedPlan (s : State) (bytes : ByteArray) : Journal s (prepare s (.typedPlan bytes)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_reload s _)
    | split
    | dsimp only

theorem journal_message_abortCandidate (s : State) (candidate : Nat) : Journal s (prepare s (.abortCandidate candidate)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_reload s _)
    | split
    | dsimp only

theorem journal_message_offer (s : State) (candidate : Candidate) : Journal s (prepare s (.offer candidate)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_reload s _)
    | split
    | dsimp only

theorem journal_message_loaded (s : State) (token : Token) (effects : List Command) : Journal s (prepare s (.loaded token effects)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_reload s _)
    | split
    | dsimp only

theorem journal_message_turnEnd (s : State)  : Journal s (prepare s (.turnEnd)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_reload s _)
    | split
    | dsimp only

theorem journal_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) : Journal s (prepare s (.checkpoint token checkpoint)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_reload s _)
    | split
    | dsimp only

theorem journal_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) : Journal s (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_reload s _)
    | split
    | dsimp only

theorem journal_message_activate (s : State) (candidate : Nat) (buffer : Nat) : Journal s (prepare s (.activate candidate buffer)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_reload s _)
    | split
    | dsimp only

theorem journal_message_activationAck (s : State) (token : Token) : Journal s (prepare s (.activationAck token)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_reload s _)
    | split
    | dsimp only

theorem journal_message_revert (s : State) (candidate : Nat) : Journal s (prepare s (.revert candidate)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact journal_frame s _ rfl rfl)
    | (solve | exact journal_reload s _)
    | split
    | dsimp only

theorem prepare_journal (s : State) (m : Message) : Journal s (prepare s m) := by
  cases m with
  | drainObserver binding grant => exact journal_message_drainObserver s binding grant
  | input binding bytes grant => exact journal_message_input s binding bytes grant
  | rejected token => exact journal_message_rejected s token
  | accepted reply => exact journal_message_accepted s reply
  | trapped token failure => exact journal_message_trapped s token failure
  | presentationFailed publication => exact journal_message_presentationFailed s publication
  | remountPrepared token generation buffer => exact journal_message_remountPrepared s token generation buffer
  | hostAck publication => exact journal_message_hostAck s publication
  | presented token commit count observerQueueEmpty => exact journal_message_presented s token commit count observerQueueEmpty
  | requestCopy origin => exact journal_message_requestCopy s origin
  | copied copy => exact journal_message_copied s copy
  | copyFailed token => exact journal_message_copyFailed s token
  | completion binding origin principal payload => exact journal_message_completion s binding origin principal payload
  | requestDelivery origin => exact journal_message_requestDelivery s origin
  | delivered token origin commit => exact journal_message_delivered s token origin commit
  | observeHost binding idle transient => exact journal_message_observeHost s binding idle transient
  | composition binding node incarnation sequence started => exact journal_message_composition s binding node incarnation sequence started
  | dispatchUnknown binding origin => exact journal_message_dispatchUnknown s binding origin
  | remounted token => exact journal_message_remounted s token
  | typedPlan bytes => exact journal_message_typedPlan s bytes
  | abortCandidate candidate => exact journal_message_abortCandidate s candidate
  | offer candidate => exact journal_message_offer s candidate
  | loaded token effects => exact journal_message_loaded s token effects
  | turnEnd => exact journal_message_turnEnd s
  | checkpoint token checkpoint => exact journal_message_checkpoint s token checkpoint
  | validate token receipts dispositions rebuildCommands buffer claim => exact journal_message_validate s token receipts dispositions rebuildCommands buffer claim
  | activate candidate buffer => exact journal_message_activate s candidate buffer
  | activationAck token => exact journal_message_activationAck s token
  | revert candidate => exact journal_message_revert s candidate

theorem finalized_journal (s : State) (r : Result) (h : Journal s r) : Journal s (withRetirements s r) := h

theorem target_fault_journal (s : State) (ds : List Directive) : Journal s (targetAdmissionFault s ds) := journal_fault s

theorem admitted_journal (s : State) (r : Result) (h : Journal s r) : Journal s (admitProposal s r) := by
  unfold admitProposal
  dsimp only
  split
  · exact finalized_journal s r h
  · exact finalized_journal s _ (target_fault_journal s _)

end LakeportSession.Supervisor.Reservation
