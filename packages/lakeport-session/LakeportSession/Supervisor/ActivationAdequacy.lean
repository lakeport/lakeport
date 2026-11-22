import LakeportSession.Supervisor.Proofs
namespace LakeportSession.Supervisor.ActivationSafety
set_option autoImplicit false

/-- A successful authoritative step retains the proposal's finite action witness.
Target-admission faults are deliberately excluded from ordinary success. -/
theorem successful_actions (s : State) (m : Message) (success : (step s m).error = none) :
    (step s m).actions = (prepare s m).actions := by
  unfold step at success ⊢
  dsimp only at success ⊢
  split at success
  · rename_i guard
    change (prepare s m).error = none at success
    simp [success] at guard
  · rename_i guard
    simp only [guard]
    rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
    · exact good.1
    · rw [bad.2.2.2.2.2] at success
      cases success

/-- Reverting restores app ownership metadata and schedules remount, but never
rolls back any part of the immediately preceding authoritative broker. -/
theorem successful_revert_broker (s : State) (candidate : Nat)
    (success : (step s (.revert candidate)).error = none) :
    (step s (.revert candidate)).state.broker = s.broker := by
  rw [step_broker_embedding, successful_actions s (.revert candidate) success]
  have empty : (prepare s (.revert candidate)).actions = [] := by
    simp only [prepare, reloadStep]
    repeat' first | split | (solve | rfl) | dsimp only
  rw [empty]
  rfl

/-- The export accepted at the cut is handed to the candidate as the exact same
closed bytes. Decoder/rebuild correctness is a separate external port gate. -/
theorem checkpoint_bytes (s : State) (t : Token) (cp : Checkpoint)
    (success : (reloadStep s (.checkpoint t cp)).error = none) :
    ∃ f, (reloadStep s (.checkpoint t cp)).state.flight = some f ∧
      f.input = cp.bytes ∧ f.token.purpose = .rebuild := by
  simp only [reloadStep] at success ⊢
  repeat' first
    | split at success
    | (solve | simp_all [ok, reject, candidateFault])
    | dsimp only at success
  all_goals simp_all [ok, reject]
  all_goals split
  all_goals first | omega | exact ⟨_, rfl, rfl, rfl⟩

theorem admitted_success_flight (s : State) (r : Result)
    (success : (admitProposal s r).error = none) :
    (admitProposal s r).state.flight = r.state.flight := by
  rcases TargetPolicy.admitted_fields s r with good | bad
  · exact good.2.2.2.1
  · rw [bad.2.2.2.2.2] at success
    cases success

theorem step_success_flight (s : State) (m : Message)
    (success : (step s m).error = none) :
    (step s m).state.flight = (prepare s m).state.flight ∧ (prepare s m).error = none := by
  unfold step at success ⊢
  dsimp only at success ⊢
  split at success
  · rename_i guard
    change (prepare s m).error = none at success
    simp [success] at guard
  · rename_i guard
    simp only [guard]
    rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
    · exact ⟨good.2.2.2.1, good.2.2.2.2.2.symm.trans success⟩
    · rw [bad.2.2.2.2.2] at success
      cases success

/-- The exact-byte export property holds at the authoritative step boundary. -/
theorem step_checkpoint_bytes (s : State) (t : Token) (cp : Checkpoint)
    (success : (step s (.checkpoint t cp)).error = none) :
    ∃ f, (step s (.checkpoint t cp)).state.flight = some f ∧
      f.input = cp.bytes ∧ f.token.purpose = .rebuild := by
  obtain ⟨same, rawSuccess⟩ := step_success_flight s (.checkpoint t cp) success
  obtain ⟨f, pending, bytes, purpose⟩ := checkpoint_bytes s t cp rawSuccess
  exact ⟨f, same.trans pending, bytes, purpose⟩

/-- Reachable correlation needed before the paused-state invariant. This is a
proof predicate; no witness or policy truth is stored in coordinator state. -/
def CutIdentity (s : State) : Prop :=
  (∀ r, s.reload = some r → paused s = false →
    s.binding = r.oldBinding ∧ s.artifact = r.oldArtifact ∧ s.grants = r.oldGrants) ∧
  (∀ r cut, s.reload = some r → r.cut = some cut →
    cut.binding = r.oldBinding ∧ cut.candidate = r.candidate.id)

theorem cut_identity_empty (s : State) (empty : s.reload = none) : CutIdentity s := by
  constructor <;> intro r
  · intro present; rw [empty] at present; cases present
  · intro cut present; rw [empty] at present; cases present

theorem cut_identity_frame (s next : State) (h : CutIdentity s)
    (reload : next.reload = s.reload) (binding : next.binding = s.binding)
    (artifact : next.artifact = s.artifact) (grants : next.grants = s.grants)
    (phase : paused next = paused s) : CutIdentity next := by
  constructor
  · intro r present before
    obtain ⟨hb, ha, hg⟩ := h.1 r (reload.symm.trans present) (phase.symm.trans before)
    exact ⟨binding.trans hb, artifact.trans ha, grants.trans hg⟩
  · intro r cut present found
    exact h.2 r cut (reload.symm.trans present) found

theorem bootstrap_cut_identity (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) :
    CutIdentity (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) :=
  cut_identity_empty _ rfl

/-- Local paused-state contract, to be established by reachable induction rather
than assumed from public raw constructors. Host readiness/composition may change. -/
def LocalPausedInv (s : State) : Prop :=
  paused s = true → ∃ r cut buffer,
    s.reload = some r ∧ r.cut = some cut ∧ r.patchBuffer = some buffer ∧
    cut.candidate = r.candidate.id ∧ cut.binding = r.oldBinding ∧
    s.binding = {cut.binding with instanceId := r.candidate.instanceId, route := ⟨cut.binding.route.value + 1⟩} ∧
    s.artifact = r.candidate.artifact ∧ s.grants = r.candidate.grants ∧
    s.copying = none ∧ s.awaiting = none ∧ s.remountBarrier = false ∧
    ∀ f, s.flight = some f → f.token.binding = s.binding ∧ f.token.purpose = .rebuild

theorem bootstrap_local_paused (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) :
    LocalPausedInv (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) := by
  intro impossible
  cases impossible

theorem cut_identity_replace (s next : State) (h : CutIdentity s) (old fresh : Reload)
    (present : s.reload = some old) (installed : next.reload = some fresh)
    (oldBinding : fresh.oldBinding = old.oldBinding)
    (oldArtifact : fresh.oldArtifact = old.oldArtifact) (oldGrants : fresh.oldGrants = old.oldGrants)
    (candidate : fresh.candidate.id = old.candidate.id) (cut : fresh.cut = old.cut)
    (binding : next.binding = s.binding) (artifact : next.artifact = s.artifact)
    (grants : next.grants = s.grants) (phase : paused next = paused s) : CutIdentity next := by
  constructor
  · intro r found before
    have same : fresh = r := Option.some.inj (installed.symm.trans found)
    subst r
    obtain ⟨hb, ha, hg⟩ := h.1 old present (phase.symm.trans before)
    exact ⟨binding.trans (hb.trans oldBinding.symm), artifact.trans (ha.trans oldArtifact.symm),
      grants.trans (hg.trans oldGrants.symm)⟩
  · intro r c found got
    have same : fresh = r := Option.some.inj (installed.symm.trans found)
    subst r
    obtain ⟨hb, hc⟩ := h.2 old c present (cut.symm.trans got)
    exact ⟨hb.trans oldBinding.symm, hc.trans candidate.symm⟩

theorem cut_identity_offer (s : State) (c : Candidate) (h : CutIdentity s) :
    CutIdentity (reloadStep s (.offer c)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | split
    | dsimp only
  constructor
  · intro r present before
    cases Option.some.inj present
    exact ⟨rfl, rfl, rfl⟩
  · intro r cut present found
    cases Option.some.inj present
    cases found

theorem cut_identity_validate (s : State) (t : Token) (rs : List Receipt) (ds : List Disposition)
    (commands : List Command) (buffer : Nat) (claim : RebuildClaim) (h : CutIdentity s) :
    CutIdentity (reloadStep s (.validate t rs ds commands buffer claim)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | split
    | dsimp only
  rename_i r present valid empty
  have before : paused s = false := by
    simp_all [paused]
  exact cut_identity_replace s _ h r {r with dispositions := ds, patchBuffer := some buffer, rebuildClaim := some claim}
    present rfl rfl rfl rfl rfl rfl rfl rfl rfl (by change false = paused s; exact before.symm)

theorem cut_identity_loaded (s : State) (t : Token) (effects : List Command) (h : CutIdentity s) :
    CutIdentity (reloadStep s (.loaded t effects)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | split
    | dsimp only
  have before : paused s = false := by simp_all [paused]
  exact cut_identity_frame s _ h rfl rfl rfl rfl (by change false = paused s; exact before.symm)

theorem cut_identity_checkpoint (s : State) (t : Token) (cp : Checkpoint) (h : CutIdentity s) :
    CutIdentity (reloadStep s (.checkpoint t cp)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | split
    | dsimp only
  rename_i r present xcut cut found notBarred valid xgrant g grant
  have before : paused s = false := by simp_all [paused]
  exact cut_identity_replace s _ h r {r with checkpoint := some cp}
    present rfl rfl rfl rfl rfl rfl rfl rfl rfl (by change false = paused s; exact before.symm)

theorem cut_identity_activate (s : State) (id buffer : Nat) (h : CutIdentity s) :
    CutIdentity (reloadStep s (.activate id buffer)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | split
    | dsimp only
  constructor
  · intro fresh same impossible
    cases impossible
  · intro fresh c same got
    exact h.2 fresh c same got

theorem cut_identity_turnEnd (s : State) (h : CutIdentity s) :
    CutIdentity (reloadStep s .turnEnd).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | split
    | dsimp only
  rename_i r present ready xgrant g grant
  have before : paused s = false := by simp_all [paused]
  have owner := h.1 r present before
  constructor
  · intro fresh same notPaused
    cases Option.some.inj same
    exact owner
  · intro fresh cut same got
    cases Option.some.inj same
    cases Option.some.inj got
    exact ⟨owner.1, rfl⟩

theorem cut_identity_reload (s : State) (m : Message) (h : CutIdentity s) :
    CutIdentity (reloadStep s m).state := by
  cases m with
  | offer c => exact cut_identity_offer s c h
  | loaded t effects => exact cut_identity_loaded s t effects h
  | turnEnd => exact cut_identity_turnEnd s h
  | checkpoint t cp => exact cut_identity_checkpoint s t cp h
  | validate t rs ds commands buffer claim => exact cut_identity_validate s t rs ds commands buffer claim h
  | activate id buffer => exact cut_identity_activate s id buffer h
  | _ =>
    simp only [reloadStep]
    repeat' first
      | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
      | (solve | exact cut_identity_empty _ rfl)
      | split
      | dsimp only

theorem publication_frame (s next : State) (actions : List Action)
    (published : publishActions s actions = some next) : ∃ b, next = {s with broker := b} := by
  unfold publishActions at published
  cases found : batch s.broker actions with
  | none => simp [found] at published
  | some b =>
    simp only [found, Option.map_some, Option.some.injEq] at published
    exact ⟨b, published.symm⟩

theorem cut_identity_begin (s : State) (purpose : Purpose) (bytes : ByteArray) (g : Grant)
    (h : CutIdentity s) : CutIdentity (beginCall s purpose bytes g).state := by
  unfold beginCall
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | split
    | dsimp only

theorem cut_identity_fault (s : State) (h : CutIdentity s) : CutIdentity (fault s).state := by
  unfold fault
  dsimp only
  cases published : publishActions s (s.awaiting.toList.flatMap Publication.origins |>.filterMap
      (fun id => if s.broker.handedOut.contains id then none else some (.withdraw id))) with
  | none =>
    cases phase : paused s <;> simp only [Bool.false_eq_true, ↓reduceIte]
    · exact cut_identity_empty _ rfl
    · exact cut_identity_frame s _ h rfl rfl rfl rfl rfl
  | some next =>
    obtain ⟨b, rfl⟩ := publication_frame s next _ published
    cases phase : paused s <;> simp only [Bool.false_eq_true, ↓reduceIte]
    · exact cut_identity_empty _ rfl
    · exact cut_identity_frame s _ h rfl rfl rfl rfl rfl

theorem cut_identity_accepted (s : State) (a : Accepted) (h : CutIdentity s) :
    CutIdentity (acceptReply s a).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_fault s h)
    | split
    | dsimp only
  all_goals
    first
      | exact cut_identity_empty _ rfl
      | rename_i next published
        obtain ⟨b, rfl⟩ := publication_frame s next _ published
        exact cut_identity_frame s _ h rfl rfl rfl rfl rfl

theorem cut_identity_publication (s next : State) (actions : List Action)
    (h : CutIdentity s) (published : publishActions s actions = some next) : CutIdentity next := by
  obtain ⟨b, rfl⟩ := publication_frame s next actions published
  exact cut_identity_frame s _ h rfl rfl rfl rfl rfl

theorem cut_identity_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload)
    (h : CutIdentity s) : CutIdentity (completion s id principal p).state := by
  unfold completion
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_publication s _ _ h (by assumption))
    | split
    | dsimp only

theorem cut_identity_presented (s : State) (t : Token) (commit : PresentationCommitId)
    (count : Nat) (empty : Bool) (h : CutIdentity s) :
    CutIdentity (presentedReply s t commit count empty).state := by
  unfold presentedReply
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_fault s h)
    | split
    | dsimp only
  rename_i next published
  obtain ⟨b, rfl⟩ := publication_frame s next _ published
  exact cut_identity_frame s _ h rfl rfl rfl rfl rfl

theorem cut_identity_ack (s : State) (publication : Publication) (h : CutIdentity s) :
    CutIdentity (ack s publication).state := by
  unfold ack
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_begin s _ _ _ h)
    | split
    | dsimp only

theorem cut_identity_copy (s : State) (id : OriginId) (h : CutIdentity s) :
    CutIdentity (requestCopy s id).state := by
  unfold requestCopy
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | split
    | dsimp only

theorem cut_identity_copied (s : State) (c : Copy) (h : CutIdentity s) :
    CutIdentity (copied s c).state := by
  unfold copied
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | split
    | dsimp only

theorem cut_identity_invalidate (s : State) (h : CutIdentity s) : CutIdentity (invalidateCut s) := by
  unfold invalidateCut
  split
  · exact h
  · exact cut_identity_empty _ rfl

theorem identity_message_drainObserver (s : State) (binding : Binding) (grant : Grant) (h : CutIdentity s) : CutIdentity (prepare s (.drainObserver binding grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | (solve | exact cut_identity_invalidate _ (cut_identity_begin s _ _ _ h))
    | (solve | exact cut_identity_begin s _ _ _ h)
    | split
    | dsimp only

theorem identity_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) (h : CutIdentity s) : CutIdentity (prepare s (.input binding bytes grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | (solve | exact cut_identity_invalidate _ (cut_identity_begin s _ _ _ h))
    | (solve | exact cut_identity_begin s _ _ _ h)
    | split
    | dsimp only

theorem identity_message_rejected (s : State) (token : Token) (h : CutIdentity s) : CutIdentity (prepare s (.rejected token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | (solve | exact cut_identity_reload s _ h)
    | split
    | dsimp only

theorem identity_message_accepted (s : State) (reply : Accepted) (h : CutIdentity s) : CutIdentity (prepare s (.accepted reply)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | (solve | exact cut_identity_accepted s _ h)
    | split
    | dsimp only

theorem identity_message_trapped (s : State) (token : Token) (failure : CallFailure) (h : CutIdentity s) : CutIdentity (prepare s (.trapped token failure)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | (solve | exact cut_identity_reload s _ h)
    | (solve | exact cut_identity_fault s h)
    | split
    | dsimp only

theorem identity_message_presentationFailed (s : State) (publication : Publication) (h : CutIdentity s) : CutIdentity (prepare s (.presentationFailed publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | (solve | exact cut_identity_begin s _ _ _ h)
    | (solve | exact cut_identity_fault s h)
    | split
    | dsimp only

theorem identity_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) (h : CutIdentity s) : CutIdentity (prepare s (.remountPrepared token generation buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | (solve | exact cut_identity_fault s h)
    | split
    | dsimp only

theorem identity_message_hostAck (s : State) (publication : Publication) (h : CutIdentity s) : CutIdentity (prepare s (.hostAck publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | (solve | exact cut_identity_ack s _ h)
    | split
    | dsimp only

theorem identity_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) (h : CutIdentity s) : CutIdentity (prepare s (.presented token commit count observerQueueEmpty)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | (solve | exact cut_identity_presented s _ _ _ _ h)
    | split
    | dsimp only

theorem identity_message_requestCopy (s : State) (origin : OriginId) (h : CutIdentity s) : CutIdentity (prepare s (.requestCopy origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | (solve | exact cut_identity_copy s _ h)
    | split
    | dsimp only

theorem identity_message_copied (s : State) (copy : Copy) (h : CutIdentity s) : CutIdentity (prepare s (.copied copy)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | (solve | exact cut_identity_copied s _ h)
    | split
    | dsimp only

theorem identity_message_copyFailed (s : State) (token : Token) (h : CutIdentity s) : CutIdentity (prepare s (.copyFailed token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | split
    | dsimp only

theorem identity_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) (h : CutIdentity s) : CutIdentity (prepare s (.completion binding origin principal payload)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | (solve | exact cut_identity_completion s _ _ _ h)
    | split
    | dsimp only

theorem identity_message_requestDelivery (s : State) (origin : OriginId) (h : CutIdentity s) : CutIdentity (prepare s (.requestDelivery origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | (solve | exact cut_identity_begin s _ _ _ h)
    | split
    | dsimp only

theorem identity_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) (h : CutIdentity s) : CutIdentity (prepare s (.delivered token origin commit)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | split
    | dsimp only

theorem identity_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) (h : CutIdentity s) : CutIdentity (prepare s (.observeHost binding idle transient)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | split
    | dsimp only

theorem identity_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) (h : CutIdentity s) : CutIdentity (prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | split
    | dsimp only

theorem identity_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) (h : CutIdentity s) : CutIdentity (prepare s (.dispatchUnknown binding origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | (solve | exact cut_identity_publication s _ _ h (by assumption))
    | split
    | dsimp only

theorem identity_message_remounted (s : State) (token : Token) (h : CutIdentity s) : CutIdentity (prepare s (.remounted token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact cut_identity_frame s _ h rfl rfl rfl rfl rfl)
    | (solve | exact cut_identity_empty _ rfl)
    | (solve | exact cut_identity_begin s _ _ _ h)
    | split
    | dsimp only

theorem identity_message_typedPlan (s : State) (bytes : ByteArray) (h : CutIdentity s) : CutIdentity (prepare s (.typedPlan bytes)).state := by
  simp only [prepare]
  exact cut_identity_reload s _ h

theorem identity_message_abortCandidate (s : State) (candidate : Nat) (h : CutIdentity s) : CutIdentity (prepare s (.abortCandidate candidate)).state := by
  simp only [prepare]
  exact cut_identity_reload s _ h

theorem identity_message_offer (s : State) (candidate : Candidate) (h : CutIdentity s) : CutIdentity (prepare s (.offer candidate)).state := by
  simp only [prepare]
  exact cut_identity_reload s _ h

theorem identity_message_loaded (s : State) (token : Token) (effects : List Command) (h : CutIdentity s) : CutIdentity (prepare s (.loaded token effects)).state := by
  simp only [prepare]
  exact cut_identity_reload s _ h

theorem identity_message_turnEnd (s : State)  (h : CutIdentity s) : CutIdentity (prepare s (.turnEnd)).state := by
  simp only [prepare]
  exact cut_identity_reload s _ h

theorem identity_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) (h : CutIdentity s) : CutIdentity (prepare s (.checkpoint token checkpoint)).state := by
  simp only [prepare]
  exact cut_identity_reload s _ h

theorem identity_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) (h : CutIdentity s) : CutIdentity (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)).state := by
  simp only [prepare]
  exact cut_identity_reload s _ h

theorem identity_message_activate (s : State) (candidate : Nat) (buffer : Nat) (h : CutIdentity s) : CutIdentity (prepare s (.activate candidate buffer)).state := by
  simp only [prepare]
  exact cut_identity_reload s _ h

theorem identity_message_activationAck (s : State) (token : Token) (h : CutIdentity s) : CutIdentity (prepare s (.activationAck token)).state := by
  simp only [prepare]
  exact cut_identity_reload s _ h

theorem identity_message_revert (s : State) (candidate : Nat) (h : CutIdentity s) : CutIdentity (prepare s (.revert candidate)).state := by
  simp only [prepare]
  exact cut_identity_reload s _ h

theorem cut_identity_prepare (s : State) (m : Message) (h : CutIdentity s) : CutIdentity (prepare s m).state := by
  cases m with
  | drainObserver binding grant => exact identity_message_drainObserver s binding grant h
  | input binding bytes grant => exact identity_message_input s binding bytes grant h
  | rejected token => exact identity_message_rejected s token h
  | accepted reply => exact identity_message_accepted s reply h
  | trapped token failure => exact identity_message_trapped s token failure h
  | presentationFailed publication => exact identity_message_presentationFailed s publication h
  | remountPrepared token generation buffer => exact identity_message_remountPrepared s token generation buffer h
  | hostAck publication => exact identity_message_hostAck s publication h
  | presented token commit count observerQueueEmpty => exact identity_message_presented s token commit count observerQueueEmpty h
  | requestCopy origin => exact identity_message_requestCopy s origin h
  | copied copy => exact identity_message_copied s copy h
  | copyFailed token => exact identity_message_copyFailed s token h
  | completion binding origin principal payload => exact identity_message_completion s binding origin principal payload h
  | requestDelivery origin => exact identity_message_requestDelivery s origin h
  | delivered token origin commit => exact identity_message_delivered s token origin commit h
  | observeHost binding idle transient => exact identity_message_observeHost s binding idle transient h
  | composition binding node incarnation sequence started => exact identity_message_composition s binding node incarnation sequence started h
  | dispatchUnknown binding origin => exact identity_message_dispatchUnknown s binding origin h
  | remounted token => exact identity_message_remounted s token h
  | typedPlan bytes => exact identity_message_typedPlan s bytes h
  | abortCandidate candidate => exact identity_message_abortCandidate s candidate h
  | offer candidate => exact identity_message_offer s candidate h
  | loaded token effects => exact identity_message_loaded s token effects h
  | turnEnd => exact identity_message_turnEnd s h
  | checkpoint token checkpoint => exact identity_message_checkpoint s token checkpoint h
  | validate token receipts dispositions rebuildCommands buffer claim => exact identity_message_validate s token receipts dispositions rebuildCommands buffer claim h
  | activate candidate buffer => exact identity_message_activate s candidate buffer h
  | activationAck token => exact identity_message_activationAck s token h
  | revert candidate => exact identity_message_revert s candidate h

theorem cut_identity_finalized (s : State) (r : Result) (h : CutIdentity r.state) :
    CutIdentity (withRetirements s r).state :=
  cut_identity_frame r.state _ h rfl rfl rfl rfl rfl

theorem cut_identity_admitted (s : State) (r : Result) (old : CutIdentity s) (h : CutIdentity r.state) :
    CutIdentity (admitProposal s r).state := by
  unfold admitProposal
  dsimp only
  split
  · exact cut_identity_finalized s r h
  · exact cut_identity_finalized s _ (cut_identity_fault s old)

theorem step_cut_identity (s : State) (m : Message) (h : CutIdentity s) :
    CutIdentity (step s m).state := by
  unfold step
  dsimp only
  split
  · exact h
  · exact cut_identity_frame (admitProposal s (prepare s m)).state _
      (cut_identity_admitted s _ h (cut_identity_prepare s m h)) rfl rfl rfl rfl rfl

theorem trace_cut_identity (s : State) (messages : List Message) (h : CutIdentity s) :
    CutIdentity (trace s messages) := by
  induction messages generalizing s with
  | nil => exact h
  | cons m rest ih => exact ih _ (step_cut_identity s m h)

theorem bootstrap_trace_cut_identity (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) (messages : List Message) :
    CutIdentity (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) :=
  trace_cut_identity _ messages (bootstrap_cut_identity binding artifact grants budget commit presentation generation ready idle policy jobsLeft)

end LakeportSession.Supervisor.ActivationSafety
