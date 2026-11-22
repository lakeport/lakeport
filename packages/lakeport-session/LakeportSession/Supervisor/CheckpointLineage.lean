import LakeportSession.Supervisor.ValidationOrigin
import LakeportSession.Supervisor.PreCut
namespace LakeportSession.Supervisor.ActivationSafety
set_option autoImplicit false

/-- Exact immutable reload identity across checkpoint retention and validation.
The checkpoint itself is tracked separately so its exact bytes remain explicit. -/
structure CheckpointKey where
  candidate : Candidate
  cut : Option Cut
  oldBinding : Binding
  oldArtifact : Artifact
  oldGrants : List Grant

def checkpointKey (r : Reload) : CheckpointKey :=
  ⟨r.candidate, r.cut, r.oldBinding, r.oldArtifact, r.oldGrants⟩

/-- Executable header admission; export nondestructiveness, decoding and rebuild
correctness are separate external port claims. -/
structure CheckpointHeader (s : State) (token : Token) (cp : Checkpoint) (old : Reload) (cut : Cut) : Prop where
  reload : s.reload = some old
  cutPresent : old.cut = some cut
  matching : Supervisor.matching s token = true
  purpose : token.purpose = .checkpoint
  phase : s.phase = .cut
  session : cp.session = s.binding.session
  nonce : cp.cut = cut.nonce
  candidate : cp.candidate = old.candidate.id
  artifact : cp.artifact = old.candidate.artifact
  bytes : cp.bytes.size ≤ s.checkpointByteLimit

theorem checkpoint_header (s : State) (token : Token) (cp : Checkpoint)
    (success : (reloadStep s (.checkpoint token cp)).error = none) :
    ∃ old cut, CheckpointHeader s token cp old cut ∧
      (reloadStep s (.checkpoint token cp)).state.reload = some {old with checkpoint := some cp} := by
  simp only [reloadStep] at success ⊢
  repeat' first
    | split at success
    | (solve | simp [reject, candidateFault] at success)
    | dsimp only at success
  rename_i old present xcut cut found noBarred allowed xgrant grant grantPresent
  refine ⟨old, cut, ?_, ?_⟩
  · constructor <;> simp_all
  · simp_all [ok]
    split
    · omega
    · rfl

theorem step_checkpoint_header (s : State) (token : Token) (cp : Checkpoint)
    (success : (step s (.checkpoint token cp)).error = none) :
    ∃ old cut, CheckpointHeader s token cp old cut ∧
      (step s (.checkpoint token cp)).state.reload = some {old with checkpoint := some cp} := by
  obtain ⟨old, cut, header, next⟩ := checkpoint_header s token cp (step_success_flight s (.checkpoint token cp) success).2
  exact ⟨old, cut, header, (step_success_reload s (.checkpoint token cp) success).trans next⟩

def CheckpointInherited (before after : State) : Prop :=
  ∀ r cp, after.reload = some r → r.checkpoint = some cp →
    ∃ old, before.reload = some old ∧ old.checkpoint = some cp ∧ checkpointKey r = checkpointKey old

def CheckpointDelta (s : State) (m : Message) (result : Result) : Prop :=
  CheckpointInherited s result.state ∨ ∃ token cp, m = .checkpoint token cp ∧ result.error = none

theorem checkpoint_inherited_frame (s next : State) (same : next.reload = s.reload) : CheckpointInherited s next := by
  intro r cp present found
  exact ⟨r, same.symm.trans present, found, rfl⟩

theorem checkpoint_inherited_empty (s next : State) (empty : next.reload = none) : CheckpointInherited s next := by
  intro r cp present found
  rw [empty] at present
  cases present

theorem checkpoint_inherited_no_export (s next : State)
    (empty : ∀ r, next.reload = some r → r.checkpoint = none) : CheckpointInherited s next := by
  intro r cp present found
  rw [empty r present] at found
  cases found

theorem checkpoint_inherited_replace (s next : State) (old fresh : Reload)
    (previous : s.reload = some old) (installed : next.reload = some fresh)
    (checkpoint : fresh.checkpoint = old.checkpoint) (key : checkpointKey fresh = checkpointKey old) :
    CheckpointInherited s next := by
  intro r cp present found
  have same : fresh = r := Option.some.inj (installed.symm.trans present)
  subst r
  exact ⟨old, previous, checkpoint.symm.trans found, key⟩

theorem checkpoint_inherited_fault (s : State) : CheckpointInherited s (fault s).state := by
  unfold fault
  dsimp only
  cases published : publishActions s (s.awaiting.toList.flatMap Publication.origins |>.filterMap
      (fun id => if s.broker.handedOut.contains id then none else some (.withdraw id))) with
  | none =>
    cases phase : paused s <;> simp only [Bool.false_eq_true, ↓reduceIte]
    · exact checkpoint_inherited_empty s _ rfl
    · exact checkpoint_inherited_frame s _ rfl
  | some next =>
    cases phase : paused s <;> simp only [Bool.false_eq_true, ↓reduceIte]
    · exact checkpoint_inherited_empty s _ rfl
    · exact checkpoint_inherited_frame s _ rfl

theorem checkpoint_inherited_begin (s : State) (purpose : Purpose) (bytes : ByteArray) (g : Grant) :
    CheckpointInherited s (beginCall s purpose bytes g).state := by
  unfold beginCall
  repeat' first | (solve | exact checkpoint_inherited_frame s _ rfl) | split | dsimp only

theorem checkpoint_inherited_accepted (s : State) (a : Accepted) : CheckpointInherited s (acceptReply s a).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_fault s)
    | split
    | dsimp only

theorem checkpoint_inherited_publication (s next : State) (actions : List Action)
    (published : publishActions s actions = some next) : CheckpointInherited s next := by
  obtain ⟨b, rfl⟩ := publication_frame s next actions published
  exact checkpoint_inherited_frame s _ rfl

theorem checkpoint_inherited_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload) :
    CheckpointInherited s (completion s id principal p).state := by
  unfold completion
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_publication s _ _ (by assumption))
    | split
    | dsimp only

theorem checkpoint_inherited_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat)
    (empty : Bool) : CheckpointInherited s (presentedReply s token commit count empty).state := by
  unfold presentedReply
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_fault s)
    | split
    | dsimp only
  rename_i next published
  obtain ⟨b, rfl⟩ := publication_frame s next _ published
  exact checkpoint_inherited_frame s _ rfl

theorem checkpoint_inherited_ack (s : State) (publication : Publication) : CheckpointInherited s (ack s publication).state := by
  unfold ack
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_begin s _ _ _)
    | split
    | dsimp only

theorem checkpoint_inherited_copy (s : State) (id : OriginId) : CheckpointInherited s (requestCopy s id).state := by
  unfold requestCopy
  repeat' first | (solve | exact checkpoint_inherited_frame s _ rfl) | split | dsimp only

theorem checkpoint_inherited_copied (s : State) (c : Copy) : CheckpointInherited s (copied s c).state := by
  unfold copied
  repeat' first | (solve | exact checkpoint_inherited_frame s _ rfl) | split | dsimp only

theorem checkpoint_inherited_invalidate (s : State) : CheckpointInherited s (invalidateCut s) := by
  unfold invalidateCut
  split
  · exact checkpoint_inherited_frame s s rfl
  · exact checkpoint_inherited_empty s _ rfl

theorem checkpoint_inherited_trans (a b c : State) (first : CheckpointInherited a b)
    (second : CheckpointInherited b c) : CheckpointInherited a c := by
  intro r cp present found
  obtain ⟨middle, old, exported, key⟩ := second r cp present found
  obtain ⟨previous, original, sameCp, oldKey⟩ := first middle cp old exported
  exact ⟨previous, original, sameCp, key.trans oldKey⟩

theorem checkpoint_inherited_offer (s : State) (c : Candidate) : CheckpointInherited s (reloadStep s (.offer c)).state := by
  simp only [reloadStep]
  repeat' first | (solve | exact checkpoint_inherited_frame s _ rfl) | split | dsimp only
  apply checkpoint_inherited_no_export
  intro r present
  cases Option.some.inj present
  rfl

theorem checkpoint_inherited_turnEnd (s : State) (h : PreCutEmpty s) : CheckpointInherited s (reloadStep s .turnEnd).state := by
  simp only [reloadStep]
  repeat' first | (solve | exact checkpoint_inherited_frame s _ rfl) | split | dsimp only
  rename_i old present ready xgrant grant found
  have before : s.phase = .loaded := by simp_all
  have noExport := (h old present (Or.inr before)).2
  apply checkpoint_inherited_no_export
  intro r installed
  cases Option.some.inj installed
  exact noExport

theorem checkpoint_inherited_validate (s : State) (token : Token) (receipts : List Receipt)
    (dispositions : List Disposition) (commands : List Command) (buffer : Nat) (claim : RebuildClaim) :
    CheckpointInherited s (reloadStep s (.validate token receipts dispositions commands buffer claim)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | split
    | dsimp only
  rename_i old present allowed empty
  exact checkpoint_inherited_replace s _ old {old with dispositions := dispositions, patchBuffer := some buffer, rebuildClaim := some claim}
    present rfl rfl rfl

theorem checkpoint_inherited_revert (s : State) (candidate : Nat) : CheckpointInherited s (reloadStep s (.revert candidate)).state := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | split
    | dsimp only

theorem checkpoint_delta_checkpoint (s : State) (token : Token) (cp : Checkpoint) :
    CheckpointDelta s (.checkpoint token cp) (reloadStep s (.checkpoint token cp)) := by
  simp only [reloadStep]
  repeat' first
    | (solve | exact Or.inl (checkpoint_inherited_frame s _ rfl))
    | (solve | exact Or.inl (checkpoint_inherited_empty s _ rfl))
    | (solve | exact Or.inr ⟨token, cp, rfl, rfl⟩)
    | split
    | dsimp only

theorem checkpoint_delta_reload (s : State) (m : Message) (h : PreCutEmpty s) : CheckpointDelta s m (reloadStep s m) := by
  cases m with
  | offer c => exact Or.inl (checkpoint_inherited_offer s c)
  | turnEnd => exact Or.inl (checkpoint_inherited_turnEnd s h)
  | validate token receipts dispositions commands buffer claim => exact Or.inl (checkpoint_inherited_validate s token receipts dispositions commands buffer claim)
  | checkpoint token cp => exact checkpoint_delta_checkpoint s token cp
  | _ =>
    simp only [reloadStep]
    repeat' first
      | (solve | exact Or.inl (checkpoint_inherited_frame s _ rfl))
      | (solve | exact Or.inl (checkpoint_inherited_empty s _ rfl))
      | split
      | dsimp only

theorem checkpoint_inherit_message_drainObserver (s : State) (binding : Binding) (grant : Grant) : CheckpointInherited s (prepare s (.drainObserver binding grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_trans s _ _ (checkpoint_inherited_begin s _ _ _) (checkpoint_inherited_invalidate _))
    | (solve | exact checkpoint_inherited_begin s _ _ _)
    | split
    | dsimp only

theorem checkpoint_inherit_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) : CheckpointInherited s (prepare s (.input binding bytes grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_trans s _ _ (checkpoint_inherited_begin s _ _ _) (checkpoint_inherited_invalidate _))
    | (solve | exact checkpoint_inherited_begin s _ _ _)
    | split
    | dsimp only

theorem checkpoint_inherit_message_rejected (s : State) (token : Token) : CheckpointInherited s (prepare s (.rejected token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_revert s _)
    | split
    | dsimp only

theorem checkpoint_inherit_message_accepted (s : State) (reply : Accepted) : CheckpointInherited s (prepare s (.accepted reply)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_accepted s _)
    | split
    | dsimp only

theorem checkpoint_inherit_message_trapped (s : State) (token : Token) (failure : CallFailure) : CheckpointInherited s (prepare s (.trapped token failure)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_revert s _)
    | (solve | exact checkpoint_inherited_fault s)
    | split
    | dsimp only

theorem checkpoint_inherit_message_presentationFailed (s : State) (publication : Publication) : CheckpointInherited s (prepare s (.presentationFailed publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_begin s _ _ _)
    | (solve | exact checkpoint_inherited_fault s)
    | split
    | dsimp only

theorem checkpoint_inherit_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) : CheckpointInherited s (prepare s (.remountPrepared token generation buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_fault s)
    | split
    | dsimp only

theorem checkpoint_inherit_message_hostAck (s : State) (publication : Publication) : CheckpointInherited s (prepare s (.hostAck publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_ack s _)
    | split
    | dsimp only

theorem checkpoint_inherit_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) : CheckpointInherited s (prepare s (.presented token commit count observerQueueEmpty)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_presented s _ _ _ _)
    | split
    | dsimp only

theorem checkpoint_inherit_message_requestCopy (s : State) (origin : OriginId) : CheckpointInherited s (prepare s (.requestCopy origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_copy s _)
    | split
    | dsimp only

theorem checkpoint_inherit_message_copied (s : State) (copy : Copy) : CheckpointInherited s (prepare s (.copied copy)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_copied s _)
    | split
    | dsimp only

theorem checkpoint_inherit_message_copyFailed (s : State) (token : Token) : CheckpointInherited s (prepare s (.copyFailed token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | split
    | dsimp only

theorem checkpoint_inherit_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) : CheckpointInherited s (prepare s (.completion binding origin principal payload)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_completion s _ _ _)
    | split
    | dsimp only

theorem checkpoint_inherit_message_requestDelivery (s : State) (origin : OriginId) : CheckpointInherited s (prepare s (.requestDelivery origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_begin s _ _ _)
    | split
    | dsimp only

theorem checkpoint_inherit_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) : CheckpointInherited s (prepare s (.delivered token origin commit)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | split
    | dsimp only

theorem checkpoint_inherit_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) : CheckpointInherited s (prepare s (.observeHost binding idle transient)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | split
    | dsimp only

theorem checkpoint_inherit_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) : CheckpointInherited s (prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | split
    | dsimp only

theorem checkpoint_inherit_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) : CheckpointInherited s (prepare s (.dispatchUnknown binding origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_publication s _ _ (by assumption))
    | split
    | dsimp only

theorem checkpoint_inherit_message_remounted (s : State) (token : Token) : CheckpointInherited s (prepare s (.remounted token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact checkpoint_inherited_frame s _ rfl)
    | (solve | exact checkpoint_inherited_empty s _ rfl)
    | (solve | exact checkpoint_inherited_begin s _ _ _)
    | split
    | dsimp only

theorem prepare_checkpoint_delta (s : State) (m : Message) (h : PreCutEmpty s) : CheckpointDelta s m (prepare s m) := by
  cases m with
  | drainObserver binding grant => exact Or.inl (checkpoint_inherit_message_drainObserver s binding grant)
  | input binding bytes grant => exact Or.inl (checkpoint_inherit_message_input s binding bytes grant)
  | rejected token => exact Or.inl (checkpoint_inherit_message_rejected s token)
  | accepted reply => exact Or.inl (checkpoint_inherit_message_accepted s reply)
  | trapped token failure => exact Or.inl (checkpoint_inherit_message_trapped s token failure)
  | presentationFailed publication => exact Or.inl (checkpoint_inherit_message_presentationFailed s publication)
  | remountPrepared token generation buffer => exact Or.inl (checkpoint_inherit_message_remountPrepared s token generation buffer)
  | hostAck publication => exact Or.inl (checkpoint_inherit_message_hostAck s publication)
  | presented token commit count observerQueueEmpty => exact Or.inl (checkpoint_inherit_message_presented s token commit count observerQueueEmpty)
  | requestCopy origin => exact Or.inl (checkpoint_inherit_message_requestCopy s origin)
  | copied copy => exact Or.inl (checkpoint_inherit_message_copied s copy)
  | copyFailed token => exact Or.inl (checkpoint_inherit_message_copyFailed s token)
  | completion binding origin principal payload => exact Or.inl (checkpoint_inherit_message_completion s binding origin principal payload)
  | requestDelivery origin => exact Or.inl (checkpoint_inherit_message_requestDelivery s origin)
  | delivered token origin commit => exact Or.inl (checkpoint_inherit_message_delivered s token origin commit)
  | observeHost binding idle transient => exact Or.inl (checkpoint_inherit_message_observeHost s binding idle transient)
  | composition binding node incarnation sequence started => exact Or.inl (checkpoint_inherit_message_composition s binding node incarnation sequence started)
  | dispatchUnknown binding origin => exact Or.inl (checkpoint_inherit_message_dispatchUnknown s binding origin)
  | remounted token => exact Or.inl (checkpoint_inherit_message_remounted s token)
  | typedPlan bytes =>
    simp only [prepare]
    exact checkpoint_delta_reload s _ h
  | abortCandidate candidate =>
    simp only [prepare]
    exact checkpoint_delta_reload s _ h
  | offer candidate =>
    simp only [prepare]
    exact checkpoint_delta_reload s _ h
  | loaded token effects =>
    simp only [prepare]
    exact checkpoint_delta_reload s _ h
  | turnEnd =>
    simp only [prepare]
    exact checkpoint_delta_reload s _ h
  | checkpoint token checkpoint =>
    simp only [prepare]
    exact checkpoint_delta_reload s _ h
  | validate token receipts dispositions rebuildCommands buffer claim =>
    simp only [prepare]
    exact checkpoint_delta_reload s _ h
  | activate candidate buffer =>
    simp only [prepare]
    exact checkpoint_delta_reload s _ h
  | activationAck token =>
    simp only [prepare]
    exact checkpoint_delta_reload s _ h
  | revert candidate =>
    simp only [prepare]
    exact checkpoint_delta_reload s _ h

theorem finalized_checkpoint_delta (s : State) (m : Message) (r : Result) (h : CheckpointDelta s m r) :
    CheckpointDelta s m (withRetirements s r) := h

theorem admitted_checkpoint_delta (s : State) (m : Message) (r : Result) (h : CheckpointDelta s m r) :
    CheckpointDelta s m (admitProposal s r) := by
  unfold admitProposal
  dsimp only
  split
  · exact finalized_checkpoint_delta s m r h
  · exact finalized_checkpoint_delta s m _ (Or.inl (checkpoint_inherited_fault s))

theorem step_checkpoint_delta (s : State) (m : Message) (h : PreCutEmpty s) : CheckpointDelta s m (step s m) := by
  unfold step
  dsimp only
  split
  · exact Or.inl (checkpoint_inherited_frame s s rfl)
  · exact admitted_checkpoint_delta s m _ (prepare_checkpoint_delta s m h)

/-- The actual source event and exact retained export; messageCp is checked
against retained cp by step_checkpoint_header when the witness is exposed. -/
def CheckpointAt (s : State) (m : Message) (key : CheckpointKey) (cp : Checkpoint) : Prop :=
  ∃ token messageCp r, m = .checkpoint token messageCp ∧ (step s m).error = none ∧
    (step s m).state.reload = some r ∧ r.checkpoint = some cp ∧ key = checkpointKey r

def CheckpointSeen (s : State) : List Message → CheckpointKey → Checkpoint → Prop
  | [], _, _ => False
  | m :: rest, key, cp => CheckpointAt s m key cp ∨ CheckpointSeen (step s m).state rest key cp

theorem trace_checkpoint_origin (s : State) (messages : List Message) (h : PreCutEmpty s) (r : Reload) (cp : Checkpoint)
    (present : (trace s messages).reload = some r) (found : r.checkpoint = some cp) :
    (∃ old, s.reload = some old ∧ old.checkpoint = some cp ∧ checkpointKey r = checkpointKey old) ∨
      CheckpointSeen s messages (checkpointKey r) cp := by
  induction messages generalizing s with
  | nil => exact Or.inl ⟨r, present, found, rfl⟩
  | cons m rest ih =>
    rcases ih (step s m).state (step_precut_empty s m h) present with before | seen
    · obtain ⟨middle, old, exported, key⟩ := before
      rcases step_checkpoint_delta s m h with inherited | fresh
      · obtain ⟨previous, original, sameCp, previousKey⟩ := inherited middle cp old exported
        exact Or.inl ⟨previous, original, sameCp, key.trans previousKey⟩
      · obtain ⟨token, messageCp, hm, good⟩ := fresh
        exact Or.inr (Or.inl ⟨token, messageCp, middle, hm, good, old, exported, key⟩)
    · exact Or.inr (Or.inr seen)

theorem checkpoint_seen_position (s : State) (messages : List Message) (key : CheckpointKey) (cp : Checkpoint)
    (seen : CheckpointSeen s messages key cp) :
    ∃ prior later m, messages = prior ++ (m :: later) ∧ CheckpointAt (trace s prior) m key cp := by
  induction messages generalizing s with
  | nil => cases seen
  | cons m rest ih =>
    rcases seen with head | tail
    · exact ⟨[], rest, m, rfl, head⟩
    · obtain ⟨prior, later, event, position, admitted⟩ := ih _ tail
      exact ⟨m :: prior, later, event, congrArg (List.cons m) position, admitted⟩

/-- A successful protocol export/header and the exact bytes handed to the
candidate at that event. This is not decoder or export-nondestructiveness truth. -/
def CheckpointAdmissionEvent (s : State) (m : Message) (key : CheckpointKey) (cp : Checkpoint) : Prop :=
  ∃ token old cut exported f,
    m = .checkpoint token cp ∧ CheckpointHeader s token cp old cut ∧
    (step s m).error = none ∧ (step s m).state.reload = some exported ∧
    exported = {old with checkpoint := some cp} ∧ key = checkpointKey exported ∧
    (step s m).state.flight = some f ∧ f.input = cp.bytes ∧ f.token.purpose = .rebuild

theorem checkpoint_admission_event (s : State) (m : Message) (key : CheckpointKey) (cp : Checkpoint)
    (event : CheckpointAt s m key cp) : CheckpointAdmissionEvent s m key cp := by
  obtain ⟨token, messageCp, r, hm, good, present, found, sameKey⟩ := event
  subst m
  obtain ⟨old, cut, header, next⟩ := step_checkpoint_header s token messageCp good
  have same : r = {old with checkpoint := some messageCp} := Option.some.inj (present.symm.trans next)
  have equalCp : messageCp = cp := by
    rw [same] at found
    exact Option.some.inj found
  cases equalCp
  obtain ⟨f, pending, bytes, purpose⟩ := step_checkpoint_bytes s token cp good
  exact ⟨token, old, cut, r, f, rfl, header, good, present, same, sameKey, pending, bytes, purpose⟩

theorem bootstrap_checkpoint_origin (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) (r : Reload) (cp : Checkpoint)
    (present : (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).reload = some r)
    (found : r.checkpoint = some cp) :
    ∃ prior later m, messages = prior ++ (m :: later) ∧
      CheckpointAdmissionEvent (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) prior) m (checkpointKey r) cp := by
  rcases trace_checkpoint_origin _ messages
      (precut_empty _ rfl) r cp present found with initial | seen
  · simp [bootstrap] at initial
  · obtain ⟨prior, later, m, position, admitted⟩ := checkpoint_seen_position _ messages (checkpointKey r) cp seen
    exact ⟨prior, later, m, position, checkpoint_admission_event _ m (checkpointKey r) cp admitted⟩

end LakeportSession.Supervisor.ActivationSafety
