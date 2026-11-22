import LakeportSession.Supervisor.ActivationAdequacy
namespace LakeportSession.Supervisor.ActivationSafety
set_option autoImplicit false

theorem local_paused_inactive (s : State) (inactive : paused s = false) : LocalPausedInv s := by
  intro active
  rw [inactive] at active
  cases active

theorem local_paused_frame (s next : State) (h : LocalPausedInv s)
    (phase : paused next = paused s) (reload : next.reload = s.reload)
    (binding : next.binding = s.binding) (artifact : next.artifact = s.artifact)
    (grants : next.grants = s.grants) (copying : next.copying = s.copying)
    (awaiting : next.awaiting = s.awaiting) (barrier : next.remountBarrier = s.remountBarrier)
    (flight : ∀ f, next.flight = some f → s.flight = some f) : LocalPausedInv next := by
  intro active
  obtain ⟨r, cut, buffer, present, found, patch, candidate, old, owner, art, gs, cp, aw, bar, pending⟩ :=
    h (phase.symm.trans active)
  refine ⟨r, cut, buffer, reload.trans present, found, patch, candidate, old,
    binding.trans owner, artifact.trans art, grants.trans gs, copying.trans cp,
    awaiting.trans aw, barrier.trans bar, ?_⟩
  intro f presentFlight
  obtain ⟨fb, purpose⟩ := pending f (flight f presentFlight)
  exact ⟨fb.trans binding.symm, purpose⟩

theorem local_paused_fault (s : State) (h : LocalPausedInv s) : LocalPausedInv (fault s).state := by
  cases phase : paused s with
  | false =>
    unfold fault
    dsimp only
    cases published : publishActions s (s.awaiting.toList.flatMap Publication.origins |>.filterMap
      (fun id => if s.broker.handedOut.contains id then none else some (.withdraw id))) with
    | none => exact local_paused_inactive _ (by change ((if paused s then s.phase else .serving) == Phase.activePendingPatch) = false; rw [phase]; rfl)
    | some next => exact local_paused_inactive _ (by change ((if paused s then s.phase else .serving) == Phase.activePendingPatch) = false; rw [phase]; rfl)
  | true =>
    obtain ⟨r, cut, buffer, present, found, patch, candidate, old, owner, art, gs, cp, aw, bar, pending⟩ := h phase
    simp only [fault, aw, Option.toList_none, List.flatMap_nil, List.filterMap_nil,
      publishActions, batch, Option.map_some, phase, ↓reduceIte]
    exact local_paused_frame s _ h rfl rfl rfl rfl rfl cp.symm aw.symm rfl
      (by intro f impossible; cases impossible)

theorem local_paused_activate (s : State) (id buffer : Nat)
    (identity : CutIdentity s) (h : LocalPausedInv s) :
    LocalPausedInv (reloadStep s (.activate id buffer)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | split
    | dsimp only
  rename_i r present xcut cut found allowed
  have sameBinding : cut.binding = s.binding := by simp_all
  have patch : r.patchBuffer = some buffer := by simp_all
  have noCopy : s.copying = none := by simp_all [idle]
  have noAwait : s.awaiting = none := by simp_all [idle]
  have noBarrier : s.remountBarrier = false := by simp_all [idle]
  obtain ⟨old, candidate⟩ := identity.2 r cut present found
  intro active
  refine ⟨r, cut, buffer, present, found, patch, candidate, old, ?_, rfl, rfl,
    noCopy, noAwait, noBarrier, ?_⟩
  · rw [sameBinding]
    rfl
  · intro f pending
    cases Option.some.inj pending
    exact ⟨rfl, rfl⟩

theorem local_paused_reload (s : State) (m : Message) (identity : CutIdentity s) (h : LocalPausedInv s) :
    LocalPausedInv (reloadStep s m).state := by
  cases m with
  | activate id buffer => exact local_paused_activate s id buffer identity h
  | _ =>
    simp only [reloadStep]
    repeat' first
      | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
      | (solve | exact local_paused_inactive _ rfl)
      | split
      | dsimp only

theorem local_paused_begin (s : State) (purpose : Purpose) (bytes : ByteArray) (g : Grant)
    (h : LocalPausedInv s) : LocalPausedInv (beginCall s purpose bytes g).state := by
  cases phase : paused s with
  | false =>
    unfold beginCall
    repeat' first
      | (solve | exact local_paused_inactive _ phase)
      | split
      | dsimp only
  | true => simpa [beginCall, phase, reject] using h

theorem local_paused_publication (s next : State) (actions : List Action)
    (h : LocalPausedInv s) (published : publishActions s actions = some next) : LocalPausedInv next := by
  obtain ⟨b, rfl⟩ := publication_frame s next actions published
  exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p)

theorem accepted_phase_inactive (s : State) :
    ((if s.phase == .offered || s.phase == .loaded then s.phase else .serving) == Phase.activePendingPatch) = false := by
  cases found : s.phase <;> rfl

theorem retained_phase_inactive (s : State)
    (allowed : (s.phase == .offered || s.phase == .loaded) = true) : paused s = false := by
  cases found : s.phase <;> simp [paused, found] at allowed ⊢

theorem accepted_state_cases (s : State) (a : Accepted) :
    (acceptReply s a).state = s ∨ (acceptReply s a).state = (fault s).state ∨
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

theorem local_paused_accepted (s : State) (a : Accepted) (h : LocalPausedInv s) :
    LocalPausedInv (acceptReply s a).state := by
  rcases accepted_state_cases s a with unchanged | failed | inactive
  · rw [unchanged]; exact h
  · rw [failed]; exact local_paused_fault s h
  · exact local_paused_inactive _ inactive

theorem local_paused_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload)
    (h : LocalPausedInv s) : LocalPausedInv (completion s id principal p).state := by
  unfold completion
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_publication s _ _ h (by assumption))
    | split
    | dsimp only

theorem local_paused_presented (s : State) (t : Token) (commit : PresentationCommitId)
    (count : Nat) (empty : Bool) (h : LocalPausedInv s) :
    LocalPausedInv (presentedReply s t commit count empty).state := by
  cases phase : paused s with
  | true =>
    obtain ⟨r, cut, buffer, present, found, patch, candidate, old, owner, art, gs, cp, aw, bar, pending⟩ := h phase
    unfold presentedReply
    simp only [aw]
    split
    · exact h
    · exact local_paused_fault s h
  | false =>
    unfold presentedReply
    repeat' first
      | (solve | exact local_paused_inactive _ phase)
      | (solve | exact local_paused_fault s h)
      | split
      | dsimp only
    rename_i next published
    obtain ⟨b, rfl⟩ := publication_frame s next _ published
    exact local_paused_inactive _ phase

theorem local_paused_ack (s : State) (publication : Publication) (h : LocalPausedInv s) :
    LocalPausedInv (ack s publication).state := by
  unfold ack
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_begin s _ _ _ h)
    | split
    | dsimp only

theorem local_paused_invalidate (s : State) (h : LocalPausedInv s) : LocalPausedInv (invalidateCut s) := by
  unfold invalidateCut
  split
  · exact h
  · exact local_paused_inactive _ rfl

theorem local_paused_requestCopy (s : State) (id : OriginId) (h : LocalPausedInv s) :
    LocalPausedInv (requestCopy s id).state := by
  cases phase : paused s with
  | true => simpa [requestCopy, phase, reject] using h
  | false =>
    unfold requestCopy
    repeat' first
      | (solve | exact local_paused_inactive _ phase)
      | split
      | dsimp only

theorem local_paused_copied (s : State) (c : Copy) (h : LocalPausedInv s) :
    LocalPausedInv (copied s c).state := by
  cases phase : paused s with
  | true => simpa [copied, phase, reject] using h
  | false =>
    unfold copied
    repeat' first
      | (solve | exact local_paused_inactive _ phase)
      | split
      | dsimp only

theorem paused_message_drainObserver (s : State) (binding : Binding) (grant : Grant) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.drainObserver binding grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | (solve | exact local_paused_invalidate _ (local_paused_begin s _ _ _ h))
    | (solve | exact local_paused_begin s _ _ _ h)
    | split
    | dsimp only

theorem paused_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.input binding bytes grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | (solve | exact local_paused_invalidate _ (local_paused_begin s _ _ _ h))
    | (solve | exact local_paused_begin s _ _ _ h)
    | split
    | dsimp only

theorem paused_message_rejected (s : State) (token : Token) (identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.rejected token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | (solve | exact local_paused_reload s _ identity h)
    | split
    | dsimp only

theorem paused_message_accepted (s : State) (reply : Accepted) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.accepted reply)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | (solve | exact local_paused_accepted s _ h)
    | split
    | dsimp only

theorem paused_message_trapped (s : State) (token : Token) (failure : CallFailure) (identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.trapped token failure)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | (solve | exact local_paused_reload s _ identity h)
    | (solve | exact local_paused_fault s h)
    | split
    | dsimp only

theorem paused_message_presentationFailed (s : State) (publication : Publication) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.presentationFailed publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | (solve | exact local_paused_begin s _ _ _ h)
    | (solve | exact local_paused_fault s h)
    | split
    | dsimp only

theorem paused_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.remountPrepared token generation buffer)).state := by
  cases phase : paused s with
  | true =>
    obtain ⟨r, cut, buffer, present, found, patch, candidate, old, owner, art, gs, cp, aw, bar, pending⟩ := h phase
    simp only [prepare, aw]
    split
    · exact h
    · exact local_paused_fault s h
  | false =>
    simp only [prepare]
    repeat' first
      | (solve | exact local_paused_inactive _ phase)
      | (solve | exact local_paused_fault s h)
      | split
      | dsimp only

theorem paused_message_hostAck (s : State) (publication : Publication) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.hostAck publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | (solve | exact local_paused_ack s _ h)
    | split
    | dsimp only

theorem paused_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.presented token commit count observerQueueEmpty)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | (solve | exact local_paused_presented s _ _ _ _ h)
    | split
    | dsimp only

theorem paused_message_requestCopy (s : State) (origin : OriginId) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.requestCopy origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | (solve | exact local_paused_requestCopy s _ h)
    | split
    | dsimp only

theorem paused_message_copied (s : State) (copy : Copy) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.copied copy)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | (solve | exact local_paused_copied s _ h)
    | split
    | dsimp only

theorem paused_message_copyFailed (s : State) (token : Token) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.copyFailed token)).state := by
  cases phase : paused s with
  | true =>
    obtain ⟨r, cut, buffer, present, found, patch, candidate, old, owner, art, gs, cp, aw, bar, pending⟩ := h phase
    simpa [prepare, cp, reject] using h
  | false =>
    simp only [prepare]
    repeat' first
      | (solve | exact local_paused_inactive _ phase)
      | split
      | dsimp only

theorem paused_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.completion binding origin principal payload)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | (solve | exact local_paused_completion s _ _ _ h)
    | split
    | dsimp only

theorem paused_message_requestDelivery (s : State) (origin : OriginId) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.requestDelivery origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | (solve | exact local_paused_begin s _ _ _ h)
    | split
    | dsimp only

theorem paused_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.delivered token origin commit)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | split
    | dsimp only

theorem paused_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.observeHost binding idle transient)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | split
    | dsimp only

theorem paused_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | split
    | dsimp only

theorem paused_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.dispatchUnknown binding origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | (solve | exact local_paused_publication s _ _ h (by assumption))
    | split
    | dsimp only

theorem paused_message_remounted (s : State) (token : Token) (_identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.remounted token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p))
    | (solve | exact local_paused_frame s _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; cases p))
    | (solve | exact local_paused_inactive _ rfl)
    | (solve | exact local_paused_begin s _ _ _ h)
    | split
    | dsimp only

theorem paused_message_typedPlan (s : State) (bytes : ByteArray) (identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.typedPlan bytes)).state := by
  simp only [prepare]
  exact local_paused_reload s _ identity h

theorem paused_message_abortCandidate (s : State) (candidate : Nat) (identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.abortCandidate candidate)).state := by
  simp only [prepare]
  exact local_paused_reload s _ identity h

theorem paused_message_offer (s : State) (candidate : Candidate) (identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.offer candidate)).state := by
  simp only [prepare]
  exact local_paused_reload s _ identity h

theorem paused_message_loaded (s : State) (token : Token) (effects : List Command) (identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.loaded token effects)).state := by
  simp only [prepare]
  exact local_paused_reload s _ identity h

theorem paused_message_turnEnd (s : State)  (identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.turnEnd)).state := by
  simp only [prepare]
  exact local_paused_reload s _ identity h

theorem paused_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) (identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.checkpoint token checkpoint)).state := by
  simp only [prepare]
  exact local_paused_reload s _ identity h

theorem paused_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) (identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)).state := by
  simp only [prepare]
  exact local_paused_reload s _ identity h

theorem paused_message_activate (s : State) (candidate : Nat) (buffer : Nat) (identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.activate candidate buffer)).state := by
  simp only [prepare]
  exact local_paused_reload s _ identity h

theorem paused_message_activationAck (s : State) (token : Token) (identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.activationAck token)).state := by
  simp only [prepare]
  exact local_paused_reload s _ identity h

theorem paused_message_revert (s : State) (candidate : Nat) (identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s (.revert candidate)).state := by
  simp only [prepare]
  exact local_paused_reload s _ identity h

theorem local_paused_prepare (s : State) (m : Message) (identity : CutIdentity s) (h : LocalPausedInv s) : LocalPausedInv (prepare s m).state := by
  cases m with
  | drainObserver binding grant => exact paused_message_drainObserver s binding grant identity h
  | input binding bytes grant => exact paused_message_input s binding bytes grant identity h
  | rejected token => exact paused_message_rejected s token identity h
  | accepted reply => exact paused_message_accepted s reply identity h
  | trapped token failure => exact paused_message_trapped s token failure identity h
  | presentationFailed publication => exact paused_message_presentationFailed s publication identity h
  | remountPrepared token generation buffer => exact paused_message_remountPrepared s token generation buffer identity h
  | hostAck publication => exact paused_message_hostAck s publication identity h
  | presented token commit count observerQueueEmpty => exact paused_message_presented s token commit count observerQueueEmpty identity h
  | requestCopy origin => exact paused_message_requestCopy s origin identity h
  | copied copy => exact paused_message_copied s copy identity h
  | copyFailed token => exact paused_message_copyFailed s token identity h
  | completion binding origin principal payload => exact paused_message_completion s binding origin principal payload identity h
  | requestDelivery origin => exact paused_message_requestDelivery s origin identity h
  | delivered token origin commit => exact paused_message_delivered s token origin commit identity h
  | observeHost binding idle transient => exact paused_message_observeHost s binding idle transient identity h
  | composition binding node incarnation sequence started => exact paused_message_composition s binding node incarnation sequence started identity h
  | dispatchUnknown binding origin => exact paused_message_dispatchUnknown s binding origin identity h
  | remounted token => exact paused_message_remounted s token identity h
  | typedPlan bytes => exact paused_message_typedPlan s bytes identity h
  | abortCandidate candidate => exact paused_message_abortCandidate s candidate identity h
  | offer candidate => exact paused_message_offer s candidate identity h
  | loaded token effects => exact paused_message_loaded s token effects identity h
  | turnEnd => exact paused_message_turnEnd s identity h
  | checkpoint token checkpoint => exact paused_message_checkpoint s token checkpoint identity h
  | validate token receipts dispositions rebuildCommands buffer claim => exact paused_message_validate s token receipts dispositions rebuildCommands buffer claim identity h
  | activate candidate buffer => exact paused_message_activate s candidate buffer identity h
  | activationAck token => exact paused_message_activationAck s token identity h
  | revert candidate => exact paused_message_revert s candidate identity h

theorem local_paused_finalized (s : State) (r : Result) (h : LocalPausedInv r.state) :
    LocalPausedInv (withRetirements s r).state :=
  local_paused_frame r.state _ h rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p)

theorem local_paused_admitted (s : State) (r : Result) (old : LocalPausedInv s) (h : LocalPausedInv r.state) :
    LocalPausedInv (admitProposal s r).state := by
  unfold admitProposal
  dsimp only
  split
  · exact local_paused_finalized s r h
  · exact local_paused_finalized s _ (local_paused_fault s old)

theorem step_local_paused (s : State) (m : Message) (identity : CutIdentity s) (h : LocalPausedInv s) :
    LocalPausedInv (step s m).state := by
  unfold step
  dsimp only
  split
  · exact h
  · exact local_paused_frame (admitProposal s (prepare s m)).state _
      (local_paused_admitted s _ h (local_paused_prepare s m identity h))
      rfl rfl rfl rfl rfl rfl rfl rfl (by intro f p; exact p)

theorem trace_local_paused (s : State) (messages : List Message) (identity : CutIdentity s) (h : LocalPausedInv s) :
    LocalPausedInv (trace s messages) := by
  induction messages generalizing s with
  | nil => exact h
  | cons m rest ih => exact ih _ (step_cut_identity s m identity) (step_local_paused s m identity h)

theorem bootstrap_trace_local_paused (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) (messages : List Message) :
    LocalPausedInv (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) :=
  trace_local_paused _ messages
    (bootstrap_cut_identity binding artifact grants budget commit presentation generation ready idle policy jobsLeft)
    (bootstrap_local_paused binding artifact grants budget commit presentation generation ready idle policy jobsLeft)

end LakeportSession.Supervisor.ActivationSafety
