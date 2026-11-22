import LakeportSession.Supervisor.DispositionDomain
import LakeportSession.Supervisor.CheckpointHealth
namespace LakeportSession.Supervisor.ActivationSafety
set_option autoImplicit false

/-- Checks on captured model data. hostIdle/observer readiness are external port
claims; this proposition proves the coordinator checks, not physical readiness. -/
structure ActivationGuard (s : State) (id buffer : Nat) (r : Reload) (cut : Cut) : Prop where
  reload : s.reload = some r
  cutPresent : r.cut = some cut
  phase : s.phase = .validated
  bufferPresent : r.patchBuffer = some buffer
  candidate : id = r.candidate.id
  binding : cut.binding = s.binding
  watermark : cut.watermark = Supervisor.watermark s
  openOrigins : cut.openOrigins = Supervisor.openOrigins s
  fresh : (s.binding.session, cut.nonce, id) ∉ s.activations
  idle : Supervisor.idle s = true
  composing : s.composing = false
  hostIdle : s.hostIdle = true
  transient : s.transient = false
  observers : s.observerQueueEmpty = true

theorem activate_guard (s : State) (id buffer : Nat)
    (success : (reloadStep s (.activate id buffer)).error = none) :
    ∃ r cut, ActivationGuard s id buffer r cut := by
  simp only [reloadStep] at success
  repeat' first
    | split at success
    | (solve | simp [reject] at success)
    | dsimp only at success
  rename_i r present xcut cut found allowed
  simp at allowed
  have fresh : (s.binding.session, cut.nonce, id) ∉ s.activations := allowed.1.1.1.1.1.2
  refine ⟨r, cut, present, found, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
  all_goals simp_all

theorem activate_no_actions (s : State) (id buffer : Nat) : (prepare s (.activate id buffer)).actions = [] := by
  simp only [prepare, reloadStep]
  repeat' first | (solve | rfl) | split | dsimp only

theorem successful_activate_broker (s : State) (id buffer : Nat)
    (success : (step s (.activate id buffer)).error = none) :
    (step s (.activate id buffer)).state.broker = s.broker := by
  rw [step_broker_embedding, successful_actions s (.activate id buffer) success, activate_no_actions]
  rfl

/-- Current dispositions and a historical admitted validation are deliberately
separate: policyOK is stated at that concrete earlier source. -/
theorem bootstrap_activation_admission (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) (id buffer : Nat)
    (success : (step (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages)
      (.activate id buffer)).error = none) :
    ∃ r cut, ActivationGuard (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) id buffer r cut ∧
      CurrentDispositionAdequacy (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) r ∧
      ∃ prior later m, messages = prior ++ (m :: later) ∧
        ValidationAdmissionEvent (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) prior) m r := by
  have raw := (step_success_flight _ (.activate id buffer) success).2
  obtain ⟨r, cut, guard⟩ := activate_guard _ id buffer raw
  exact ⟨r, cut, guard,
    bootstrap_current_dispositions binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages r guard.reload (Or.inl guard.phase),
    bootstrap_validated_admission_origin binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages r guard.reload (Or.inl guard.phase)⟩

theorem bootstrap_cas_unique (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) (messages : List Message) :
    (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).activations.Nodup :=
  trace_activation_nodup _ messages List.nodup_nil

theorem admitted_success_phase (s : State) (r : Result)
    (success : (admitProposal s r).error = none) : (admitProposal s r).state.phase = r.state.phase := by
  unfold admitProposal at success ⊢
  dsimp only at success ⊢
  split at success
  · rename_i allowed
    simp only [allowed]
    rfl
  · change (fault s).error = none at success
    rw [fault_error] at success
    cases success

theorem step_success_phase (s : State) (m : Message) (success : (step s m).error = none) :
    (step s m).state.phase = (prepare s m).state.phase := by
  unfold step at success ⊢
  dsimp only at success ⊢
  split at success
  · rename_i guard
    change (prepare s m).error = none at success
    simp [success] at guard
  · rename_i guard
    simp only [guard]
    exact admitted_success_phase s _ success

theorem step_success_cas_fields (s : State) (m : Message) (success : (step s m).error = none) :
    (step s m).state.binding = (prepare s m).state.binding ∧
    (step s m).state.nextNonce = (prepare s m).state.nextNonce ∧
    (step s m).state.activations = (prepare s m).state.activations := by
  unfold step at success ⊢
  dsimp only at success ⊢
  split at success
  · rename_i guard
    change (prepare s m).error = none at success
    simp [success] at guard
  · rename_i guard
    simp only [guard]
    rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
    · exact ⟨good.2.1, good.2.2.1, good.2.2.2.2.1⟩
    · rw [bad.2.2.2.2.2] at success
      cases success

theorem activate_result (s : State) (id buffer : Nat)
    (success : (reloadStep s (.activate id buffer)).error = none) :
    ∃ r cut, s.reload = some r ∧ r.cut = some cut ∧
      (reloadStep s (.activate id buffer)).state.binding =
        {s.binding with instanceId := r.candidate.instanceId, route := ⟨s.binding.route.value + 1⟩} ∧
      (reloadStep s (.activate id buffer)).state.nextNonce = s.nextNonce + 1 ∧
      (reloadStep s (.activate id buffer)).state.activations = s.activations ++ [(s.binding.session, cut.nonce, id)] ∧
      (reloadStep s (.activate id buffer)).state.phase = .activePendingPatch := by
  simp only [reloadStep] at success ⊢
  repeat' first | split at success | (solve | simp [reject] at success) | dsimp only at success
  rename_i r present xcut cut found allowed
  simp at allowed
  have fresh : (s.binding.session, cut.nonce, id) ∉ s.activations := allowed.1.1.1.1.1.2
  refine ⟨r, cut, present, found, ?_, ?_, ?_, ?_⟩
  all_goals simp_all [ok]

/-- Actual one-shot switch publication; no app-state or decoder theorem is inferred. -/
theorem successful_activation_record (s : State) (id buffer : Nat)
    (success : (step s (.activate id buffer)).error = none) :
    ∃ r cut, s.reload = some r ∧ r.cut = some cut ∧
      (step s (.activate id buffer)).state.binding =
        {s.binding with instanceId := r.candidate.instanceId, route := ⟨s.binding.route.value + 1⟩} ∧
      (step s (.activate id buffer)).state.nextNonce = s.nextNonce + 1 ∧
      (step s (.activate id buffer)).state.activations = s.activations ++ [(s.binding.session, cut.nonce, id)] ∧
      (step s (.activate id buffer)).state.phase = .activePendingPatch := by
  obtain ⟨r, cut, present, found, binding, nonce, cas, phase⟩ :=
    activate_result s id buffer (step_success_flight s (.activate id buffer) success).2
  obtain ⟨hb, hn, hc⟩ := step_success_cas_fields s (.activate id buffer) success
  exact ⟨r, cut, present, found, hb.trans binding, hn.trans nonce, hc.trans cas,
    (step_success_phase s (.activate id buffer) success).trans phase⟩

/-- An activation's retained export/header precedes its actual admitted
validation. Policy checks are historical; disposition coverage is current. -/
theorem bootstrap_activation_ordered_admission (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) (id buffer : Nat)
    (success : (step (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages)
      (.activate id buffer)).error = none) :
    ∃ r cut cp priorV laterV validation priorC laterC checkpoint,
      ActivationGuard (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) id buffer r cut ∧
      CurrentDispositionAdequacy (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) r ∧
      r.checkpoint = some cp ∧ messages = priorV ++ (validation :: laterV) ∧
      ValidationAdmissionEvent (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) priorV) validation r ∧
      priorV = priorC ++ (checkpoint :: laterC) ∧
      CheckpointAdmissionEvent (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) priorC) checkpoint (checkpointKey r) cp := by
  obtain ⟨r, cut, guard, current, historical⟩ :=
    bootstrap_activation_admission binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages id buffer success
  obtain ⟨cp, priorV, laterV, validation, priorC, laterC, checkpoint, found, positionV, admittedV, positionC, admittedC⟩ :=
    bootstrap_validation_checkpoint_order binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages r guard.reload (Or.inl guard.phase)
  exact ⟨r, cut, cp, priorV, laterV, validation, priorC, laterC, checkpoint, guard, current, found, positionV, admittedV, positionC, admittedC⟩

end LakeportSession.Supervisor.ActivationSafety
