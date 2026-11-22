import LakeportSession.Supervisor.PausedInvariant
namespace LakeportSession.Supervisor.ActivationSafety
set_option autoImplicit false

/-- Structural broker channels stay fixed during one contiguous activation pause.
Completion and unknown records may append; these are not snapshot equalities. -/
structure PauseFrame (before after : Broker) : Prop where
  budget : after.budget = before.budget
  table : after.table = before.table
  released : after.released = before.released
  handedOut : after.handedOut = before.handedOut
  withdrawn : after.withdrawn = before.withdrawn
  deliveries : after.deliveries = before.deliveries
  completions : ∃ suffix, after.completions = before.completions ++ suffix
  unknown : ∃ suffix, after.unknown = before.unknown ++ suffix

def PauseAction : Action → Prop
  | .complete _ _ | .markUnknown _ => True
  | .enroll _ _ | .releaseRecorded _ | .commitBegin _ | .withdraw _ | .deliveredAppCommit _ _ => False

def PauseActions (r : Result) : Prop := ∀ a, a ∈ r.actions → PauseAction a

theorem pause_frame_refl (b : Broker) : PauseFrame b b :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl, ⟨[], by simp⟩, ⟨[], by simp⟩⟩

theorem pause_frame_trans (a b c : Broker) (first : PauseFrame a b) (second : PauseFrame b c) : PauseFrame a c := by
  obtain ⟨cs, hc⟩ := first.completions
  obtain ⟨ds, hd⟩ := second.completions
  obtain ⟨us, hu⟩ := first.unknown
  obtain ⟨vs, hv⟩ := second.unknown
  exact ⟨second.budget.trans first.budget, second.table.trans first.table,
    second.released.trans first.released, second.handedOut.trans first.handedOut,
    second.withdrawn.trans first.withdrawn, second.deliveries.trans first.deliveries,
    ⟨cs ++ ds, by rw [hd, hc, List.append_assoc]⟩,
    ⟨us ++ vs, by rw [hv, hu, List.append_assoc]⟩⟩

theorem broker_pause_action (b : Broker) (a : Action) (allowed : PauseAction a) :
    PauseFrame b (LakeportSession.step b a).state := by
  cases a <;> simp only [PauseAction] at allowed
  all_goals try contradiction
  all_goals simp only [LakeportSession.step, complete, markUnknown]
  all_goals
    repeat' first
      | (solve | exact pause_frame_refl b)
      | (solve | exact ⟨rfl, rfl, rfl, rfl, rfl, rfl, ⟨[], by simp [LakeportSession.accept]⟩, ⟨_, rfl⟩⟩)
      | (solve | exact ⟨rfl, rfl, rfl, rfl, rfl, rfl, ⟨_, rfl⟩, ⟨[], by simp [LakeportSession.accept]⟩⟩)
      | split
      | dsimp only

theorem broker_pause_run (b : Broker) (actions : List Action)
    (allowed : ∀ a, a ∈ actions → PauseAction a) : PauseFrame b (LakeportSession.run b actions) := by
  induction actions generalizing b with
  | nil => exact pause_frame_refl b
  | cons a rest ih =>
    exact pause_frame_trans b _ _ (broker_pause_action b a (allowed a (by simp)))
      (ih _ (by intro next member; exact allowed next (List.mem_cons_of_mem a member)))

theorem pause_actions_empty (r : Result) (empty : r.actions = []) : PauseActions r := by
  intro a member
  rw [empty] at member
  cases member

theorem paused_fault_empty (s : State) (h : LocalPausedInv s) (active : paused s = true) :
    (fault s).actions = [] := by
  obtain ⟨r, cut, buffer, present, found, patch, candidate, old, owner, art, gs, cp, aw, bar, pending⟩ := h active
  simp [fault, aw, publishActions, batch]

theorem accepted_journal_cases (s : State) (a : Accepted) :
    (acceptReply s a).actions = [] ∨ (acceptReply s a).actions = (fault s).actions ∨
      paused (acceptReply s a).state = false := by
  unfold acceptReply
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr (Or.inl rfl))
    | (solve | exact Or.inr (Or.inr (accepted_phase_inactive s)))
    | (solve | exact Or.inr (Or.inr rfl))
    | (solve | exact Or.inr (Or.inr (retained_phase_inactive s (by assumption))))
    | split
    | dsimp only

theorem paused_accepted_actions (s : State) (a : Accepted) (h : LocalPausedInv s)
    (active : paused s = true) (remains : paused (acceptReply s a).state = true) :
    PauseActions (acceptReply s a) := by
  rcases accepted_journal_cases s a with empty | failed | inactive
  · exact pause_actions_empty _ empty
  · exact pause_actions_empty _ (failed.trans (paused_fault_empty s h active))
  · rw [inactive] at remains; cases remains

theorem reload_journal_cases (s : State) (m : Message) :
    (reloadStep s m).actions = [] ∨ paused (reloadStep s m).state = false := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact Or.inl rfl)
      | (solve | exact Or.inr rfl)
      | split
      | dsimp only

theorem paused_reload_actions (s : State) (m : Message)
    (remains : paused (reloadStep s m).state = true) : PauseActions (reloadStep s m) := by
  rcases reload_journal_cases s m with empty | inactive
  · exact pause_actions_empty _ empty
  · rw [inactive] at remains; cases remains

theorem begin_no_actions (s : State) (purpose : Purpose) (bytes : ByteArray) (g : Grant) :
    (beginCall s purpose bytes g).actions = [] := by
  unfold beginCall
  repeat' first | (solve | rfl) | split | dsimp only

theorem paused_presented_actions (s : State) (t : Token) (commit : PresentationCommitId)
    (count : Nat) (empty : Bool) (h : LocalPausedInv s) (active : paused s = true) :
    PauseActions (presentedReply s t commit count empty) := by
  obtain ⟨r, cut, buffer, present, found, patch, candidate, old, owner, art, gs, cp, aw, bar, pending⟩ := h active
  unfold presentedReply
  simp only [aw]
  split
  · exact pause_actions_empty _ rfl
  · exact pause_actions_empty _ (paused_fault_empty s h active)

theorem completion_pause_actions (s : State) (id : OriginId) (principal : Nat) (p : Payload) :
    PauseActions (completion s id principal p) := by
  unfold completion
  repeat' first
    | (solve | exact pause_actions_empty _ rfl)
    | (solve | simp [PauseActions, PauseAction, ok])
    | split
    | dsimp only

def PauseCases (r : Result) : Prop := PauseActions r ∨ paused r.state = false

theorem paused_fault_cases (s : State) (h : LocalPausedInv s) (active : paused s = true) : PauseCases (fault s) :=
  Or.inl (pause_actions_empty _ (paused_fault_empty s h active))

theorem paused_accepted_cases (s : State) (a : Accepted) (h : LocalPausedInv s) (active : paused s = true) :
    PauseCases (acceptReply s a) := by
  rcases accepted_journal_cases s a with empty | failed | inactive
  · exact Or.inl (pause_actions_empty _ empty)
  · exact Or.inl (pause_actions_empty _ (failed.trans (paused_fault_empty s h active)))
  · exact Or.inr inactive

theorem paused_reload_cases (s : State) (m : Message) : PauseCases (reloadStep s m) := by
  rcases reload_journal_cases s m with empty | inactive
  · exact Or.inl (pause_actions_empty _ empty)
  · exact Or.inr inactive

theorem revert_no_actions (s : State) (id : Nat) : (reloadStep s (.revert id)).actions = [] := by
  simp only [reloadStep]
  repeat' first | (solve | rfl) | split | dsimp only

theorem ack_no_actions (s : State) (publication : Publication) : (ack s publication).actions = [] := by
  unfold ack
  repeat' first | (solve | rfl) | (solve | exact begin_no_actions s _ _ _) | split | dsimp only

theorem requestCopy_no_actions (s : State) (id : OriginId) : (requestCopy s id).actions = [] := by
  unfold requestCopy
  repeat' first | (solve | rfl) | split | dsimp only

theorem pause_cases_message_drainObserver (s : State) (binding : Binding) (grant : Grant) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.drainObserver binding grant)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | (solve | exact Or.inl (pause_actions_empty _ (begin_no_actions s .drainObserver ByteArray.empty grant)))
    | split
    | dsimp only

theorem pause_cases_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.input binding bytes grant)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | (solve | exact Or.inl (pause_actions_empty _ (begin_no_actions s .input bytes grant)))
    | split
    | dsimp only

theorem pause_cases_message_rejected (s : State) (token : Token) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.rejected token)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | (solve | exact Or.inl (pause_actions_empty _ (revert_no_actions s _)))
    | split
    | dsimp only

theorem pause_cases_message_accepted (s : State) (reply : Accepted) (h : LocalPausedInv s) (active : paused s = true) : PauseCases (prepare s (.accepted reply)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | (solve | exact paused_accepted_cases s _ h active)
    | split
    | dsimp only

theorem pause_cases_message_trapped (s : State) (token : Token) (failure : CallFailure) (h : LocalPausedInv s) (active : paused s = true) : PauseCases (prepare s (.trapped token failure)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | (solve | exact Or.inl (pause_actions_empty _ (revert_no_actions s _)))
    | (solve | exact paused_fault_cases s h active)
    | split
    | dsimp only

theorem pause_cases_message_presentationFailed (s : State) (publication : Publication) (h : LocalPausedInv s) (active : paused s = true) : PauseCases (prepare s (.presentationFailed publication)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | (solve | exact Or.inl (pause_actions_empty _ (begin_no_actions s _ _ _)))
    | (solve | exact paused_fault_cases s h active)
    | split
    | dsimp only

theorem pause_cases_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) (h : LocalPausedInv s) (active : paused s = true) : PauseCases (prepare s (.remountPrepared token generation buffer)) := by
  obtain ⟨r, cut, buffer, present, found, patch, candidate, old, owner, art, gs, cp, aw, bar, pending⟩ := h active
  simp only [prepare, aw]
  split
  · exact Or.inl (pause_actions_empty _ rfl)
  · exact paused_fault_cases s h active

theorem pause_cases_message_hostAck (s : State) (publication : Publication) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.hostAck publication)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | (solve | exact Or.inl (pause_actions_empty _ (ack_no_actions s _)))
    | split
    | dsimp only

theorem pause_cases_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) (h : LocalPausedInv s) (active : paused s = true) : PauseCases (prepare s (.presented token commit count observerQueueEmpty)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | (solve | exact Or.inl (paused_presented_actions s _ _ _ _ h active))
    | split
    | dsimp only

theorem pause_cases_message_requestCopy (s : State) (origin : OriginId) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.requestCopy origin)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | (solve | exact Or.inl (pause_actions_empty _ (requestCopy_no_actions s _)))
    | split
    | dsimp only

theorem pause_cases_message_copied (s : State) (copy : Copy) (_h : LocalPausedInv s) (active : paused s = true) : PauseCases (prepare s (.copied copy)) := by
  simp [prepare, copied, active, reject, PauseCases, PauseActions]

theorem pause_cases_message_copyFailed (s : State) (token : Token) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.copyFailed token)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | split
    | dsimp only

theorem pause_cases_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.completion binding origin principal payload)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | (solve | exact Or.inl (completion_pause_actions s _ _ _))
    | split
    | dsimp only

theorem pause_cases_message_requestDelivery (s : State) (origin : OriginId) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.requestDelivery origin)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | (solve | exact Or.inl (pause_actions_empty _ (begin_no_actions s _ _ _)))
    | split
    | dsimp only

theorem pause_cases_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.delivered token origin commit)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | split
    | dsimp only

theorem pause_cases_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.observeHost binding idle transient)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | split
    | dsimp only

theorem pause_cases_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.composition binding node incarnation sequence started)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | split
    | dsimp only

theorem pause_cases_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.dispatchUnknown binding origin)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | (solve | simp [PauseCases, PauseActions, PauseAction, ok])
    | split
    | dsimp only

theorem pause_cases_message_remounted (s : State) (token : Token) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.remounted token)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl (pause_actions_empty _ rfl))
    | (solve | exact Or.inr rfl)
    | (solve | exact Or.inl (pause_actions_empty _ (begin_no_actions s _ _ _)))
    | split
    | dsimp only

theorem pause_cases_message_typedPlan (s : State) (bytes : ByteArray) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.typedPlan bytes)) := by
  simp only [prepare]
  exact paused_reload_cases s _

theorem pause_cases_message_abortCandidate (s : State) (candidate : Nat) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.abortCandidate candidate)) := by
  simp only [prepare]
  exact paused_reload_cases s _

theorem pause_cases_message_offer (s : State) (candidate : Candidate) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.offer candidate)) := by
  simp only [prepare]
  exact paused_reload_cases s _

theorem pause_cases_message_loaded (s : State) (token : Token) (effects : List Command) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.loaded token effects)) := by
  simp only [prepare]
  exact paused_reload_cases s _

theorem pause_cases_message_turnEnd (s : State)  (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.turnEnd)) := by
  simp only [prepare]
  exact paused_reload_cases s _

theorem pause_cases_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.checkpoint token checkpoint)) := by
  simp only [prepare]
  exact paused_reload_cases s _

theorem pause_cases_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)) := by
  simp only [prepare]
  exact paused_reload_cases s _

theorem pause_cases_message_activate (s : State) (candidate : Nat) (buffer : Nat) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.activate candidate buffer)) := by
  simp only [prepare]
  exact paused_reload_cases s _

theorem pause_cases_message_activationAck (s : State) (token : Token) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.activationAck token)) := by
  simp only [prepare]
  exact paused_reload_cases s _

theorem pause_cases_message_revert (s : State) (candidate : Nat) (_h : LocalPausedInv s) (_active : paused s = true) : PauseCases (prepare s (.revert candidate)) := by
  simp only [prepare]
  exact paused_reload_cases s _

theorem paused_prepare_cases (s : State) (m : Message) (h : LocalPausedInv s) (active : paused s = true) : PauseCases (prepare s m) := by
  cases m with
  | drainObserver binding grant => exact pause_cases_message_drainObserver s binding grant h active
  | input binding bytes grant => exact pause_cases_message_input s binding bytes grant h active
  | rejected token => exact pause_cases_message_rejected s token h active
  | accepted reply => exact pause_cases_message_accepted s reply h active
  | trapped token failure => exact pause_cases_message_trapped s token failure h active
  | presentationFailed publication => exact pause_cases_message_presentationFailed s publication h active
  | remountPrepared token generation buffer => exact pause_cases_message_remountPrepared s token generation buffer h active
  | hostAck publication => exact pause_cases_message_hostAck s publication h active
  | presented token commit count observerQueueEmpty => exact pause_cases_message_presented s token commit count observerQueueEmpty h active
  | requestCopy origin => exact pause_cases_message_requestCopy s origin h active
  | copied copy => exact pause_cases_message_copied s copy h active
  | copyFailed token => exact pause_cases_message_copyFailed s token h active
  | completion binding origin principal payload => exact pause_cases_message_completion s binding origin principal payload h active
  | requestDelivery origin => exact pause_cases_message_requestDelivery s origin h active
  | delivered token origin commit => exact pause_cases_message_delivered s token origin commit h active
  | observeHost binding idle transient => exact pause_cases_message_observeHost s binding idle transient h active
  | composition binding node incarnation sequence started => exact pause_cases_message_composition s binding node incarnation sequence started h active
  | dispatchUnknown binding origin => exact pause_cases_message_dispatchUnknown s binding origin h active
  | remounted token => exact pause_cases_message_remounted s token h active
  | typedPlan bytes => exact pause_cases_message_typedPlan s bytes h active
  | abortCandidate candidate => exact pause_cases_message_abortCandidate s candidate h active
  | offer candidate => exact pause_cases_message_offer s candidate h active
  | loaded token effects => exact pause_cases_message_loaded s token effects h active
  | turnEnd => exact pause_cases_message_turnEnd s h active
  | checkpoint token checkpoint => exact pause_cases_message_checkpoint s token checkpoint h active
  | validate token receipts dispositions rebuildCommands buffer claim => exact pause_cases_message_validate s token receipts dispositions rebuildCommands buffer claim h active
  | activate candidate buffer => exact pause_cases_message_activate s candidate buffer h active
  | activationAck token => exact pause_cases_message_activationAck s token h active
  | revert candidate => exact pause_cases_message_revert s candidate h active

theorem pause_cases_finalized (s : State) (r : Result) (h : PauseCases r) :
    PauseCases (withRetirements s r) := h

theorem pause_cases_admitted (s : State) (r : Result) (old : LocalPausedInv s)
    (active : paused s = true) (h : PauseCases r) : PauseCases (admitProposal s r) := by
  unfold admitProposal
  dsimp only
  split
  · exact pause_cases_finalized s r h
  · exact pause_cases_finalized s _ (paused_fault_cases s old active)

theorem step_pause_cases (s : State) (m : Message) (h : LocalPausedInv s) (active : paused s = true) :
    PauseCases (step s m) := by
  unfold step
  dsimp only
  split
  · exact Or.inl (pause_actions_empty _ rfl)
  · exact pause_cases_admitted s _ h active (paused_prepare_cases s m h active)

theorem paused_step_actions (s : State) (m : Message) (h : LocalPausedInv s)
    (active : paused s = true) (remains : paused (step s m).state = true) : PauseActions (step s m) := by
  rcases step_pause_cases s m h active with allowed | inactive
  · exact allowed
  · rw [inactive] at remains; cases remains

theorem paused_step_frame (s : State) (m : Message) (h : LocalPausedInv s)
    (active : paused s = true) (remains : paused (step s m).state = true) :
    PauseFrame s.broker (step s m).state.broker := by
  rw [step_broker_embedding]
  exact broker_pause_run s.broker _ (paused_step_actions s m h active remains)

/-- One contiguous pause, tested against actual intermediate step states. This
excludes leaving a pause and later beginning an unrelated activation. -/
def RemainsPaused (s : State) : List Message → Prop
  | [] => True
  | m :: rest => paused (step s m).state = true ∧ RemainsPaused (step s m).state rest

theorem paused_trace_frame (s : State) (messages : List Message) (identity : CutIdentity s)
    (h : LocalPausedInv s) (active : paused s = true) (remains : RemainsPaused s messages) :
    PauseFrame s.broker (trace s messages).broker := by
  induction messages generalizing s with
  | nil => exact pause_frame_refl s.broker
  | cons m rest ih =>
    exact pause_frame_trans s.broker _ _ (paused_step_frame s m h active remains.1)
      (ih _ (step_cut_identity s m identity) (step_local_paused s m identity h) remains.1 remains.2)

theorem bootstrap_paused_trace_frame (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (prior suffix : List Message)
    (active : paused (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) prior) = true)
    (remains : RemainsPaused (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) prior) suffix) :
    PauseFrame (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) prior).broker
      (trace (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) prior) suffix).broker :=
  paused_trace_frame _ suffix
    (bootstrap_trace_cut_identity binding artifact grants budget commit presentation generation ready idle policy jobsLeft prior)
    (bootstrap_trace_local_paused binding artifact grants budget commit presentation generation ready idle policy jobsLeft prior) active remains

theorem step_actions_empty (s : State) (m : Message)
    (raw : (prepare s m).actions = []) (faultEmpty : (fault s).actions = []) :
    (step s m).actions = [] := by
  unfold step
  dsimp only
  split
  · rfl
  · rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
    · exact good.1.trans raw
    · exact bad.1.trans faultEmpty

/-- Includes rejection and authority-admission fault branches from a healthy
pause. Completions/unknown received before this revert remain in full. -/
theorem paused_revert_broker (s : State) (candidate : Nat) (h : LocalPausedInv s)
    (active : paused s = true) : (step s (.revert candidate)).state.broker = s.broker := by
  rw [step_broker_embedding,
    step_actions_empty s (.revert candidate) (revert_no_actions s candidate) (paused_fault_empty s h active)]
  rfl

theorem rejected_no_actions (s : State) (token : Token) : (prepare s (.rejected token)).actions = [] := by
  simp only [prepare]
  repeat' first | (solve | rfl) | (solve | exact revert_no_actions s _) | split | dsimp only

theorem paused_trapped_empty (s : State) (token : Token) (failure : CallFailure)
    (h : LocalPausedInv s) (active : paused s = true) : (prepare s (.trapped token failure)).actions = [] := by
  simp only [prepare]
  repeat' first
    | (solve | rfl)
    | (solve | exact revert_no_actions s _)
    | (solve | exact paused_fault_empty s h active)
    | split
    | dsimp only

theorem paused_rejected_broker (s : State) (token : Token) (h : LocalPausedInv s)
    (active : paused s = true) : (step s (.rejected token)).state.broker = s.broker := by
  rw [step_broker_embedding,
    step_actions_empty s (.rejected token) (rejected_no_actions s token) (paused_fault_empty s h active)]
  rfl

theorem paused_trapped_broker (s : State) (token : Token) (failure : CallFailure)
    (h : LocalPausedInv s) (active : paused s = true) : (step s (.trapped token failure)).state.broker = s.broker := by
  rw [step_broker_embedding,
    step_actions_empty s (.trapped token failure) (paused_trapped_empty s token failure h active) (paused_fault_empty s h active)]
  rfl

end LakeportSession.Supervisor.ActivationSafety
