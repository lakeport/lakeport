import LakeportSession.Supervisor.CutControl
import LakeportSession.Supervisor.CutInvalidation
namespace LakeportSession.Supervisor.ActivationSafety
set_option autoImplicit false

def CallGood (r : Result) : Prop := r.error = none ∨ Calls.emittedCalls r.directives = []

theorem begin_call_cases (s : State) (purpose : Purpose) (bytes : ByteArray) (g : Grant) : CallGood (beginCall s purpose bytes g) := by
  unfold beginCall
  repeat' first | (solve | exact Or.inl rfl) | (solve | exact Or.inr rfl) | split | dsimp only

theorem ordinary_prepare_call_cases (s : State) (m : Message) (ordinary : OrdinaryRequest m) : CallGood (prepare s m) := by
  cases m with
  | input binding bytes grant =>
    simp only [prepare]
    repeat' first
      | (solve | exact Or.inr rfl)
      | (solve | exact begin_call_cases s .input bytes grant)
      | split
      | dsimp only
  | drainObserver binding grant =>
    simp only [prepare]
    repeat' first
      | (solve | exact Or.inr rfl)
      | (solve | exact begin_call_cases s .drainObserver ByteArray.empty grant)
      | split
      | dsimp only
  | requestDelivery origin =>
    simp only [prepare]
    repeat' first
      | (solve | exact Or.inr rfl)
      | (solve | exact begin_call_cases s .delivery _ _)
      | split
      | dsimp only
  | _ => contradiction

theorem ordinary_call_success (s : State) (m : Message) (ordinary : OrdinaryRequest m) (token : Token)
    (member : token ∈ Calls.emittedCalls (prepare s m).directives) : (prepare s m).error = none := by
  rcases ordinary_prepare_call_cases s m ordinary with good | empty
  · exact good
  · rw [empty] at member; cases member

theorem step_call_projection (s : State) (m : Message) (token : Token)
    (member : token ∈ Calls.emittedCalls (step s m).directives) :
    token ∈ Calls.emittedCalls (prepare s m).directives ∧ (step s m).state.reload = (prepare s m).state.reload := by
  unfold step at member ⊢
  dsimp only at member ⊢
  split at member
  · cases member
  · rename_i admitted
    simp only [admitted]
    rw [Calls.calls_append, Calls.ordinary_calls, Calls.journal_no_calls, List.append_nil] at member
    unfold admitProposal at member ⊢
    dsimp only at member ⊢
    split at member
    · rename_i allowed
      simp only [allowed]
      exact ⟨by simpa only [Calls.finalized_calls] using member, rfl⟩
    · rw [Calls.finalized_calls, Calls.target_fault_no_calls] at member
      cases member

theorem offer_has_no_calls (s : State) (r : Reload) (candidate : Candidate) (present : s.reload = some r) :
    Calls.emittedCalls (prepare s (.offer candidate)).directives = [] := by
  cases policy : s.policy <;> simp [prepare, reloadStep, present, policy, Calls.emittedCalls, reject]

theorem cut_turnEnd_no_calls (s : State) (active : CutPhase s) : Calls.emittedCalls (prepare s .turnEnd).directives = [] := by
  rcases active with phase | phase | phase <;> cases present : s.reload <;>
    simp [prepare, reloadStep, present, phase, Calls.emittedCalls, reject]

theorem checkpoint_call_instance (s : State) (r : Reload) (oldToken : Token) (cp : Checkpoint) (token : Token)
    (present : s.reload = some r) (member : token ∈ Calls.emittedCalls (prepare s (.checkpoint oldToken cp)).directives) :
    token.binding.instanceId = r.candidate.instanceId := by
  simp only [prepare, reloadStep, present] at member
  repeat' first
    | (solve | simp [Calls.emittedCalls, reject, candidateFault] at member)
    | split at member
    | dsimp only at member
  simp only [ok, Calls.emittedCalls, List.filterMap_cons, List.filterMap_nil,
    List.mem_singleton] at member
  cases member
  rfl

def ReplyOnlyReload : Message → Prop
  | .typedPlan _ | .abortCandidate _ | .loaded _ _ | .validate _ _ _ _ _ _ |
    .activate _ _ | .activationAck _ | .revert _ => True
  | _ => False

theorem reply_only_reload_no_calls (s : State) (m : Message) (kind : ReplyOnlyReload m) :
    Calls.emittedCalls (prepare s m).directives = [] := by
  cases m <;> simp only [ReplyOnlyReload] at kind
  all_goals try contradiction
  all_goals simp only [prepare, reloadStep]
  all_goals repeat' first | (solve | rfl) | split | dsimp only

theorem completion_prepared_no_calls (s : State) (binding : Binding) (id : OriginId) (principal : Nat) (p : Payload) :
    Calls.emittedCalls (prepare s (.completion binding id principal p)).directives = [] := by
  simp only [prepare]
  split
  · rfl
  · exact Calls.completion_no_calls s id principal p

theorem copyFailed_no_calls (s : State) (token : Token) : Calls.emittedCalls (prepare s (.copyFailed token)).directives = [] := by
  simp only [prepare]
  split <;> rfl

theorem observe_no_calls (s : State) (binding : Binding) (idle transient : Bool) :
    Calls.emittedCalls (prepare s (.observeHost binding idle transient)).directives = [] := by
  simp only [prepare]
  split <;> rfl

theorem no_call_member (r : Result) (token : Token) (empty : Calls.emittedCalls r.directives = [])
    (member : token ∈ Calls.emittedCalls r.directives) : False := by
  rw [empty] at member
  cases member

theorem cut_not_pre_offer (s : State) (active : CutPhase s) : s.phase ≠ .offered ∧ s.phase ≠ .loaded := by
  rcases active with phase | phase | phase <;> simp [phase]

theorem ordinary_cut_call_clears (s : State) (m : Message) (ordinary : OrdinaryRequest m) (token : Token)
    (active : CutPhase s) (member : token ∈ Calls.emittedCalls (prepare s m).directives) :
    (prepare s m).state.reload = none :=
  prepared_ordinary_clears s m ordinary (ordinary_call_success s m ordinary token member)
    (cut_not_pre_offer s active).1 (cut_not_pre_offer s active).2

/-- Every old-instance ordinary call discards the cut. The other admitted app
call is the candidate rebuild, whose instance is distinct from cut.binding. -/
theorem prepare_old_cut_call (s : State) (m : Message) (r : Reload) (cut : Cut) (token : Token)
    (identity : CutIdentity s) (seed : CandidateSeed s) (quiet : CutQuiescent s)
    (present : s.reload = some r) (found : r.cut = some cut) (active : CutPhase s)
    (member : token ∈ Calls.emittedCalls (prepare s m).directives) :
    token.binding.instanceId ≠ cut.binding.instanceId ∨ (prepare s m).state.reload = none := by
  cases m with
  | input binding bytes grant => exact Or.inr (ordinary_cut_call_clears s _ trivial token active member)
  | drainObserver binding grant => exact Or.inr (ordinary_cut_call_clears s _ trivial token active member)
  | requestDelivery origin => exact Or.inr (ordinary_cut_call_clears s _ trivial token active member)
  | checkpoint oldToken cp =>
    apply Or.inl
    rw [checkpoint_call_instance s r oldToken cp token present member]
    exact cut_candidate_other s r cut identity seed present found
  | hostAck publication =>
    rw [cut_host_ack_prepared s publication quiet active] at member
    cases member
  | presentationFailed publication =>
    rw [cut_presentation_failed_prepared s publication quiet active] at member
    cases member
  | remounted oldToken =>
    rw [cut_remounted_prepared s oldToken quiet active] at member
    cases member
  | offer candidate => exact False.elim (no_call_member _ token (offer_has_no_calls s r candidate present) member)
  | turnEnd => exact False.elim (no_call_member _ token (cut_turnEnd_no_calls s active) member)
  | rejected oldToken => exact False.elim (no_call_member _ token (Calls.rejected_no_calls s oldToken) member)
  | trapped oldToken failure => exact False.elim (no_call_member _ token (Calls.trapped_no_calls s oldToken failure) member)
  | accepted reply => exact False.elim (no_call_member _ token (Calls.accepted_no_calls s reply) member)
  | remountPrepared oldToken generation buffer => exact False.elim (no_call_member _ token (Calls.remount_prepared_no_calls s oldToken generation buffer) member)
  | presented oldToken commit count empty => exact False.elim (no_call_member _ token (Calls.presented_no_calls s oldToken commit count empty) member)
  | requestCopy origin => exact False.elim (no_call_member _ token (Calls.copy_request_no_calls s origin) member)
  | copied copy => exact False.elim (no_call_member _ token (Calls.copied_no_calls s copy) member)
  | copyFailed oldToken => exact False.elim (no_call_member _ token (copyFailed_no_calls s oldToken) member)
  | completion binding origin principal payload => exact False.elim (no_call_member _ token (completion_prepared_no_calls s binding origin principal payload) member)
  | delivered oldToken origin commit => cases member
  | observeHost binding idle transient => exact False.elim (no_call_member _ token (observe_no_calls s binding idle transient) member)
  | composition binding node incarnation sequence started => exact False.elim (no_call_member _ token (Calls.composition_no_calls s binding node incarnation sequence started) member)
  | dispatchUnknown binding origin => exact False.elim (no_call_member _ token (Calls.unknown_no_calls s binding origin) member)
  | typedPlan bytes => exact False.elim (no_call_member _ token (reply_only_reload_no_calls s (.typedPlan bytes) trivial) member)
  | abortCandidate candidate => exact False.elim (no_call_member _ token (reply_only_reload_no_calls s (.abortCandidate candidate) trivial) member)
  | loaded oldToken effects => exact False.elim (no_call_member _ token (reply_only_reload_no_calls s (.loaded oldToken effects) trivial) member)
  | validate oldToken receipts dispositions commands buffer claim => exact False.elim (no_call_member _ token (reply_only_reload_no_calls s (.validate oldToken receipts dispositions commands buffer claim) trivial) member)
  | activate candidate buffer => exact False.elim (no_call_member _ token (reply_only_reload_no_calls s (.activate candidate buffer) trivial) member)
  | activationAck oldToken => exact False.elim (no_call_member _ token (reply_only_reload_no_calls s (.activationAck oldToken) trivial) member)
  | revert candidate => exact False.elim (no_call_member _ token (reply_only_reload_no_calls s (.revert candidate) trivial) member)

theorem step_old_cut_call (s : State) (m : Message) (r : Reload) (cut : Cut) (token : Token)
    (identity : CutIdentity s) (seed : CandidateSeed s) (quiet : CutQuiescent s)
    (present : s.reload = some r) (found : r.cut = some cut) (active : CutPhase s)
    (member : token ∈ Calls.emittedCalls (step s m).directives) :
    token.binding.instanceId ≠ cut.binding.instanceId ∨ (step s m).state.reload = none := by
  obtain ⟨raw, same⟩ := step_call_projection s m token member
  rcases prepare_old_cut_call s m r cut token identity seed quiet present found active raw with other | discarded
  · exact Or.inl other
  · exact Or.inr (same.trans discarded)

theorem call_directive_member (ds : List Directive) (token : Token) (member : .call token ∈ ds) :
    token ∈ Calls.emittedCalls ds := List.mem_filterMap.mpr ⟨.call token, member, rfl⟩

/-- All actual .call outputs are covered, including acknowledgment/remount
control intents. Candidate rebuild calls are not calls to the cut's old instance.
The checkpoint export that defines the cut starts from loaded and is exempt. -/
theorem bootstrap_old_instance_call_invalidates_cut (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) (m : Message) (r : Reload) (cut : Cut) (token : Token)
    (present : (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).reload = some r)
    (found : r.cut = some cut)
    (active : CutPhase (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages))
    (member : .call token ∈ (step (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) m).directives)
    (oldInstance : token.binding.instanceId = cut.binding.instanceId) :
    (step (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) m).state.reload = none := by
  rcases step_old_cut_call _ m r cut token
      (bootstrap_trace_cut_identity binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages)
      (bootstrap_candidate_seed binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages)
      (bootstrap_cut_quiet binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages)
      present found active (call_directive_member _ token member) with different | discarded
  · exact False.elim (different oldInstance)
  · exact discarded

theorem step_no_calls (s : State) (m : Message) (empty : Calls.emittedCalls (prepare s m).directives = []) :
    Calls.emittedCalls (step s m).directives = [] := by
  cases output : Calls.emittedCalls (step s m).directives with
  | nil => rfl
  | cons token rest =>
    have member : token ∈ Calls.emittedCalls (step s m).directives := by rw [output]; simp
    have raw := (step_call_projection s m token member).1
    rw [empty] at raw
    cases raw

theorem begin_paused_no_calls (s : State) (purpose : Purpose) (bytes : ByteArray) (g : Grant)
    (active : paused s = true) : Calls.emittedCalls (beginCall s purpose bytes g).directives = [] := by
  simp [beginCall, active, Calls.emittedCalls, reject]

theorem ack_paused_no_calls (s : State) (publication : Publication) (active : paused s = true) :
    Calls.emittedCalls (ack s publication).directives = [] := by
  simp [ack, active, Calls.emittedCalls, reject]

theorem paused_reload_no_calls (s : State) (m : Message) (active : paused s = true) :
    Calls.emittedCalls (reloadStep s m).directives = [] := by
  have phase : s.phase = .activePendingPatch := by simpa [paused] using active
  cases m <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | rfl)
      | (solve | simp_all [Calls.emittedCalls, reject, ok, candidateFault])
      | split
      | dsimp only

theorem paused_prepare_no_calls (s : State) (m : Message) (active : paused s = true) :
    Calls.emittedCalls (prepare s m).directives = [] := by
  cases m with
  | input binding bytes grant =>
    simp only [prepare]
    repeat' first | (solve | rfl) | (solve | exact begin_paused_no_calls s .input bytes grant active) | split | dsimp only
  | drainObserver binding grant =>
    simp only [prepare]
    repeat' first | (solve | rfl) | (solve | exact begin_paused_no_calls s .drainObserver ByteArray.empty grant active) | split | dsimp only
  | requestDelivery origin =>
    simp only [prepare]
    repeat' first | (solve | rfl) | (solve | exact begin_paused_no_calls s .delivery _ _ active) | split | dsimp only
  | hostAck publication => exact ack_paused_no_calls s publication active
  | presentationFailed publication => simp [prepare, active, Calls.emittedCalls, reject]
  | remounted token =>
    simp only [prepare]
    repeat' first | (solve | rfl) | (solve | exact begin_paused_no_calls s .presentationAck _ _ active) | split | dsimp only
  | offer candidate => exact paused_reload_no_calls s (.offer candidate) active
  | turnEnd => exact paused_reload_no_calls s .turnEnd active
  | checkpoint token cp => exact paused_reload_no_calls s (.checkpoint token cp) active
  | rejected token => exact Calls.rejected_no_calls s token
  | trapped token failure => exact Calls.trapped_no_calls s token failure
  | accepted reply => exact Calls.accepted_no_calls s reply
  | remountPrepared token generation buffer => exact Calls.remount_prepared_no_calls s token generation buffer
  | presented token commit count empty => exact Calls.presented_no_calls s token commit count empty
  | requestCopy origin => exact Calls.copy_request_no_calls s origin
  | copied copy => exact Calls.copied_no_calls s copy
  | copyFailed token => exact copyFailed_no_calls s token
  | completion binding origin principal payload => exact completion_prepared_no_calls s binding origin principal payload
  | delivered token origin commit => rfl
  | observeHost binding idle transient => exact observe_no_calls s binding idle transient
  | composition binding node incarnation sequence started => exact Calls.composition_no_calls s binding node incarnation sequence started
  | dispatchUnknown binding origin => exact Calls.unknown_no_calls s binding origin
  | typedPlan bytes => exact reply_only_reload_no_calls s (.typedPlan bytes) trivial
  | abortCandidate candidate => exact reply_only_reload_no_calls s (.abortCandidate candidate) trivial
  | loaded token effects => exact reply_only_reload_no_calls s (.loaded token effects) trivial
  | validate token receipts dispositions commands buffer claim => exact reply_only_reload_no_calls s (.validate token receipts dispositions commands buffer claim) trivial
  | activate candidate buffer => exact reply_only_reload_no_calls s (.activate candidate buffer) trivial
  | activationAck token => exact reply_only_reload_no_calls s (.activationAck token) trivial
  | revert candidate => exact reply_only_reload_no_calls s (.revert candidate) trivial

/-- Actual activation-pending output contains no .call directive. Host patch,
isolation and recovery directives have their separate typed meanings. -/
theorem paused_step_no_calls (s : State) (m : Message) (active : paused s = true) :
    Calls.emittedCalls (step s m).directives = [] := step_no_calls s m (paused_prepare_no_calls s m active)

theorem paused_step_no_call_directive (s : State) (m : Message) (token : Token) (active : paused s = true) :
    .call token ∉ (step s m).directives := by
  intro member
  have actual := call_directive_member _ token member
  rw [paused_step_no_calls s m active] at actual
  cases actual

end LakeportSession.Supervisor.ActivationSafety
