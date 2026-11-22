import LakeportSession.Supervisor.ValidationOrigin
import LakeportSession.Supervisor.PausedInvariant
import LakeportSession.Supervisor.BrokerLifecycle
import LakeportSession.Supervisor.JournalEmbedding
namespace LakeportSession.Supervisor.ActivationSafety
set_option autoImplicit false

/-- Exactly the state read by dispositionsOK/openOrigins. Handout, completion and
unknown channels are intentionally absent; ownership metadata is retained. -/
structure DispositionFrame (before after : State) : Prop where
  owned : after.owned = before.owned
  table : after.broker.table = before.broker.table
  withdrawn : after.broker.withdrawn = before.broker.withdrawn
  deliveries : after.broker.deliveries = before.broker.deliveries

structure BrokerDispositionFrame (before after : Broker) : Prop where
  table : after.table = before.table
  withdrawn : after.withdrawn = before.withdrawn
  deliveries : after.deliveries = before.deliveries

def DomainAction : Action → Prop
  | .releaseRecorded _ | .commitBegin _ | .markUnknown _ | .complete _ _ => True
  | .enroll _ _ | .withdraw _ | .deliveredAppCommit _ _ => False

def DomainCases (s : State) (r : Result) : Prop := DispositionFrame s r.state ∨ ¬ValidatedPhase r.state

def ValidatedDomain (s : State) : Prop :=
  ∀ r, s.reload = some r → ValidatedPhase s → dispositionsOK s r.candidate r.dispositions = true

theorem disposition_frame_refl (s : State) : DispositionFrame s s := ⟨rfl, rfl, rfl, rfl⟩

theorem disposition_frame_trans (a b c : State) (first : DispositionFrame a b) (second : DispositionFrame b c) :
    DispositionFrame a c := ⟨second.owned.trans first.owned, second.table.trans first.table,
      second.withdrawn.trans first.withdrawn, second.deliveries.trans first.deliveries⟩

theorem disposition_frame_checked (s next : State) (c : Candidate) (ds : List Disposition)
    (frame : DispositionFrame s next) : dispositionsOK next c ds = dispositionsOK s c ds := by
  simp only [dispositionsOK, openOrigins, frame.owned, frame.table, frame.withdrawn, frame.deliveries]

theorem broker_domain_refl (b : Broker) : BrokerDispositionFrame b b := ⟨rfl, rfl, rfl⟩

theorem broker_domain_trans (a b c : Broker) (first : BrokerDispositionFrame a b) (second : BrokerDispositionFrame b c) :
    BrokerDispositionFrame a c := ⟨second.table.trans first.table, second.withdrawn.trans first.withdrawn,
      second.deliveries.trans first.deliveries⟩

theorem broker_domain_action (b : Broker) (a : Action) (allowed : DomainAction a) :
    BrokerDispositionFrame b (LakeportSession.step b a).state := by
  cases a <;> simp only [DomainAction] at allowed
  all_goals try contradiction
  all_goals simp only [LakeportSession.step, releaseRecorded, commitBegin, markUnknown, complete]
  all_goals repeat' first | (solve | exact ⟨rfl, rfl, rfl⟩) | split | dsimp only

theorem broker_domain_run (b : Broker) (actions : List Action)
    (allowed : ∀ a, a ∈ actions → DomainAction a) : BrokerDispositionFrame b (LakeportSession.run b actions) := by
  induction actions generalizing b with
  | nil => exact broker_domain_refl b
  | cons a rest ih =>
    exact broker_domain_trans b _ _ (broker_domain_action b a (allowed a (by simp)))
      (ih _ (by intro next member; exact allowed next (List.mem_cons_of_mem a member)))

theorem disposition_publication (s next : State) (actions : List Action)
    (published : publishActions s actions = some next) (allowed : ∀ a, a ∈ actions → DomainAction a) :
    DispositionFrame s next := by
  obtain ⟨b, rfl⟩ := publication_frame s next actions published
  have same : LakeportSession.run s.broker actions = b := batch_embedding s.broker actions b (by
    unfold publishActions at published
    cases found : batch s.broker actions <;> simp_all)
  have frame := broker_domain_run s.broker actions allowed
  rw [same] at frame
  exact ⟨rfl, frame.table, frame.withdrawn, frame.deliveries⟩

theorem domain_fault_cases (s : State) (h : LocalPausedInv s) : DomainCases s (fault s) := by
  cases phase : paused s with
  | false =>
    unfold fault
    dsimp only
    cases published : publishActions s (s.awaiting.toList.flatMap Publication.origins |>.filterMap
      (fun id => if s.broker.handedOut.contains id then none else some (.withdraw id))) with
    | none =>
      apply Or.inr
      simp only [phase, Bool.false_eq_true, ↓reduceIte, ValidatedPhase]
      exact serving_not_validated
    | some next =>
      apply Or.inr
      simp only [phase, Bool.false_eq_true, ↓reduceIte, ValidatedPhase]
      exact serving_not_validated
  | true =>
    obtain ⟨r, cut, buffer, present, found, patch, candidate, old, owner, art, gs, cp, aw, bar, pending⟩ := h phase
    simp only [fault, aw, Option.toList_none, List.flatMap_nil, List.filterMap_nil,
      publishActions, batch, Option.map_some]
    exact Or.inl ⟨rfl, rfl, rfl, rfl⟩

theorem domain_accepted_cases (s : State) (a : Accepted) (h : LocalPausedInv s) : DomainCases s (acceptReply s a) := by
  rcases accepted_validation_cases s a with unchanged | failed | inactive
  · exact Or.inl (by rw [unchanged]; exact disposition_frame_refl s)
  · change DispositionFrame s (acceptReply s a).state ∨ ¬ValidatedPhase (acceptReply s a).state
    rw [failed]
    exact domain_fault_cases s h
  · exact Or.inr inactive

theorem domain_begin (s : State) (purpose : Purpose) (bytes : ByteArray) (g : Grant) :
    DispositionFrame s (beginCall s purpose bytes g).state := by
  unfold beginCall
  repeat' first | (solve | exact ⟨rfl, rfl, rfl, rfl⟩) | split | dsimp only

theorem domain_invalidate (s : State) : DispositionFrame s (invalidateCut s) := by
  unfold invalidateCut
  split <;> exact ⟨rfl, rfl, rfl, rfl⟩

theorem domain_singleton (a : Action) (allowed : DomainAction a) : ∀ next, next ∈ [a] → DomainAction next := by
  intro next member
  cases List.mem_singleton.mp member
  exact allowed

theorem domain_releases (ids : List OriginId) : ∀ a, a ∈ ids.map Action.releaseRecorded → DomainAction a := by
  intro a member
  obtain ⟨id, known, rfl⟩ := List.mem_map.mp member
  trivial

theorem domain_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload) : DomainCases s (completion s id principal p) := by
  unfold completion
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact Or.inl (disposition_publication s _ [.markUnknown id] (by assumption) (domain_singleton _ trivial)))
    | (solve | exact Or.inl (disposition_publication s _ [.complete id p] (by assumption) (domain_singleton _ trivial)))
    | split
    | dsimp only

theorem domain_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat)
    (empty : Bool) (h : LocalPausedInv s) : DomainCases s (presentedReply s token commit count empty) := by
  unfold presentedReply
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact domain_fault_cases s h)
    | split
    | dsimp only
  rename_i next published
  have frame := disposition_publication s next _ published (domain_releases _)
  exact Or.inl ⟨frame.owned, frame.table, frame.withdrawn, frame.deliveries⟩

theorem domain_copied (s : State) (c : Copy) : DomainCases s (copied s c) := by
  unfold copied
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | split
    | dsimp only
  have frame := broker_domain_action s.broker (.commitBegin c.origin) trivial
  exact Or.inl ⟨rfl, frame.table, frame.withdrawn, frame.deliveries⟩

theorem domain_ack (s : State) (publication : Publication) : DomainCases s (ack s publication) := by
  unfold ack
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact Or.inl (domain_begin s _ _ _))
    | split
    | dsimp only

theorem domain_copy (s : State) (id : OriginId) : DomainCases s (requestCopy s id) := by
  unfold requestCopy
  repeat' first | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩) | split | dsimp only

theorem domain_reload (s : State) (m : Message) : DomainCases s (reloadStep s m) := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
      | (solve | apply Or.inr; simp [ValidatedPhase, ok, candidateFault])
      | split
      | dsimp only

theorem domain_message_drainObserver (s : State) (binding : Binding) (grant : Grant) (_h : LocalPausedInv s) : DomainCases s (prepare s (.drainObserver binding grant)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact Or.inl (disposition_frame_trans s _ _ (domain_begin s _ _ _) (domain_invalidate _)))
    | (solve | exact Or.inl (domain_begin s _ _ _))
    | split
    | dsimp only

theorem domain_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) (_h : LocalPausedInv s) : DomainCases s (prepare s (.input binding bytes grant)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact Or.inl (disposition_frame_trans s _ _ (domain_begin s _ _ _) (domain_invalidate _)))
    | (solve | exact Or.inl (domain_begin s _ _ _))
    | split
    | dsimp only

theorem domain_message_rejected (s : State) (token : Token) (_h : LocalPausedInv s) : DomainCases s (prepare s (.rejected token)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact domain_reload s _)
    | split
    | dsimp only

theorem domain_message_accepted (s : State) (reply : Accepted) (h : LocalPausedInv s) : DomainCases s (prepare s (.accepted reply)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact domain_accepted_cases s _ h)
    | split
    | dsimp only

theorem domain_message_trapped (s : State) (token : Token) (failure : CallFailure) (h : LocalPausedInv s) : DomainCases s (prepare s (.trapped token failure)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact domain_reload s _)
    | (solve | exact domain_fault_cases s h)
    | split
    | dsimp only

theorem domain_message_presentationFailed (s : State) (publication : Publication) (h : LocalPausedInv s) : DomainCases s (prepare s (.presentationFailed publication)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact Or.inl (domain_begin s _ _ _))
    | (solve | exact domain_fault_cases s h)
    | split
    | dsimp only

theorem domain_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) (h : LocalPausedInv s) : DomainCases s (prepare s (.remountPrepared token generation buffer)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact domain_fault_cases s h)
    | split
    | dsimp only

theorem domain_message_hostAck (s : State) (publication : Publication) (_h : LocalPausedInv s) : DomainCases s (prepare s (.hostAck publication)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact domain_ack s _)
    | split
    | dsimp only

theorem domain_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) (h : LocalPausedInv s) : DomainCases s (prepare s (.presented token commit count observerQueueEmpty)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact domain_presented s _ _ _ _ h)
    | split
    | dsimp only

theorem domain_message_requestCopy (s : State) (origin : OriginId) (_h : LocalPausedInv s) : DomainCases s (prepare s (.requestCopy origin)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact domain_copy s _)
    | split
    | dsimp only

theorem domain_message_copied (s : State) (copy : Copy) (_h : LocalPausedInv s) : DomainCases s (prepare s (.copied copy)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact domain_copied s _)
    | split
    | dsimp only

theorem domain_message_copyFailed (s : State) (token : Token) (_h : LocalPausedInv s) : DomainCases s (prepare s (.copyFailed token)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | split
    | dsimp only

theorem domain_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) (_h : LocalPausedInv s) : DomainCases s (prepare s (.completion binding origin principal payload)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact domain_completion s _ _ _)
    | split
    | dsimp only

theorem domain_message_requestDelivery (s : State) (origin : OriginId) (_h : LocalPausedInv s) : DomainCases s (prepare s (.requestDelivery origin)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact Or.inl (domain_begin s _ _ _))
    | split
    | dsimp only
  rename_i o p found completion noDelivery noError
  have frame := domain_begin s .delivery p.body o.grant
  exact Or.inl ⟨frame.owned, frame.table, frame.withdrawn, frame.deliveries⟩

theorem domain_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) (_h : LocalPausedInv s) : DomainCases s (prepare s (.delivered token origin commit)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | split
    | dsimp only

theorem domain_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) (_h : LocalPausedInv s) : DomainCases s (prepare s (.observeHost binding idle transient)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | split
    | dsimp only

theorem domain_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) (_h : LocalPausedInv s) : DomainCases s (prepare s (.composition binding node incarnation sequence started)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | split
    | dsimp only

theorem domain_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) (_h : LocalPausedInv s) : DomainCases s (prepare s (.dispatchUnknown binding origin)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact Or.inl (disposition_publication s _ [.markUnknown origin] (by assumption) (domain_singleton _ trivial)))
    | split
    | dsimp only

theorem domain_message_remounted (s : State) (token : Token) (_h : LocalPausedInv s) : DomainCases s (prepare s (.remounted token)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl ⟨rfl, rfl, rfl, rfl⟩)
    | (solve | exact Or.inl (domain_begin s _ _ _))
    | split
    | dsimp only

theorem domain_message_typedPlan (s : State) (bytes : ByteArray) (_h : LocalPausedInv s) : DomainCases s (prepare s (.typedPlan bytes)) := by
  simp only [prepare]
  exact domain_reload s _

theorem domain_message_abortCandidate (s : State) (candidate : Nat) (_h : LocalPausedInv s) : DomainCases s (prepare s (.abortCandidate candidate)) := by
  simp only [prepare]
  exact domain_reload s _

theorem domain_message_offer (s : State) (candidate : Candidate) (_h : LocalPausedInv s) : DomainCases s (prepare s (.offer candidate)) := by
  simp only [prepare]
  exact domain_reload s _

theorem domain_message_loaded (s : State) (token : Token) (effects : List Command) (_h : LocalPausedInv s) : DomainCases s (prepare s (.loaded token effects)) := by
  simp only [prepare]
  exact domain_reload s _

theorem domain_message_turnEnd (s : State)  (_h : LocalPausedInv s) : DomainCases s (prepare s (.turnEnd)) := by
  simp only [prepare]
  exact domain_reload s _

theorem domain_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) (_h : LocalPausedInv s) : DomainCases s (prepare s (.checkpoint token checkpoint)) := by
  simp only [prepare]
  exact domain_reload s _

theorem domain_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) (_h : LocalPausedInv s) : DomainCases s (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)) := by
  simp only [prepare]
  exact domain_reload s _

theorem domain_message_activate (s : State) (candidate : Nat) (buffer : Nat) (_h : LocalPausedInv s) : DomainCases s (prepare s (.activate candidate buffer)) := by
  simp only [prepare]
  exact domain_reload s _

theorem domain_message_activationAck (s : State) (token : Token) (_h : LocalPausedInv s) : DomainCases s (prepare s (.activationAck token)) := by
  simp only [prepare]
  exact domain_reload s _

theorem domain_message_revert (s : State) (candidate : Nat) (_h : LocalPausedInv s) : DomainCases s (prepare s (.revert candidate)) := by
  simp only [prepare]
  exact domain_reload s _

theorem prepare_domain_cases (s : State) (m : Message) (h : LocalPausedInv s) : DomainCases s (prepare s m) := by
  cases m with
  | drainObserver binding grant => exact domain_message_drainObserver s binding grant h
  | input binding bytes grant => exact domain_message_input s binding bytes grant h
  | rejected token => exact domain_message_rejected s token h
  | accepted reply => exact domain_message_accepted s reply h
  | trapped token failure => exact domain_message_trapped s token failure h
  | presentationFailed publication => exact domain_message_presentationFailed s publication h
  | remountPrepared token generation buffer => exact domain_message_remountPrepared s token generation buffer h
  | hostAck publication => exact domain_message_hostAck s publication h
  | presented token commit count observerQueueEmpty => exact domain_message_presented s token commit count observerQueueEmpty h
  | requestCopy origin => exact domain_message_requestCopy s origin h
  | copied copy => exact domain_message_copied s copy h
  | copyFailed token => exact domain_message_copyFailed s token h
  | completion binding origin principal payload => exact domain_message_completion s binding origin principal payload h
  | requestDelivery origin => exact domain_message_requestDelivery s origin h
  | delivered token origin commit => exact domain_message_delivered s token origin commit h
  | observeHost binding idle transient => exact domain_message_observeHost s binding idle transient h
  | composition binding node incarnation sequence started => exact domain_message_composition s binding node incarnation sequence started h
  | dispatchUnknown binding origin => exact domain_message_dispatchUnknown s binding origin h
  | remounted token => exact domain_message_remounted s token h
  | typedPlan bytes => exact domain_message_typedPlan s bytes h
  | abortCandidate candidate => exact domain_message_abortCandidate s candidate h
  | offer candidate => exact domain_message_offer s candidate h
  | loaded token effects => exact domain_message_loaded s token effects h
  | turnEnd => exact domain_message_turnEnd s h
  | checkpoint token checkpoint => exact domain_message_checkpoint s token checkpoint h
  | validate token receipts dispositions rebuildCommands buffer claim => exact domain_message_validate s token receipts dispositions rebuildCommands buffer claim h
  | activate candidate buffer => exact domain_message_activate s candidate buffer h
  | activationAck token => exact domain_message_activationAck s token h
  | revert candidate => exact domain_message_revert s candidate h

theorem finalized_domain_cases (s : State) (r : Result) (h : DomainCases s r) :
    DomainCases s (withRetirements s r) := by
  rcases h with frame | inactive
  · exact Or.inl ⟨frame.owned, frame.table, frame.withdrawn, frame.deliveries⟩
  · exact Or.inr inactive

theorem admitted_domain_cases (s : State) (r : Result) (health : LocalPausedInv s) (h : DomainCases s r) :
    DomainCases s (admitProposal s r) := by
  unfold admitProposal
  dsimp only
  split
  · exact finalized_domain_cases s r h
  · exact finalized_domain_cases s _ (domain_fault_cases s health)

theorem step_domain_cases (s : State) (m : Message) (health : LocalPausedInv s) : DomainCases s (step s m) := by
  unfold step
  dsimp only
  split
  · exact Or.inl (disposition_frame_refl s)
  · have embedded : (admitProposal s (prepare s m)).state.broker =
        LakeportSession.run s.broker (admitProposal s (prepare s m)).actions :=
      Reservation.admitted_journal s _ (Reservation.prepare_journal s m)
    rw [← embedded]
    exact admitted_domain_cases s _ health (prepare_domain_cases s m health)

theorem active_domain_frame (s : State) (m : Message) (health : LocalPausedInv s)
    (active : ValidatedPhase (step s m).state) : DispositionFrame s (step s m).state := by
  rcases step_domain_cases s m health with frame | inactive
  · exact frame
  · exact False.elim (inactive active)

theorem step_validated_domain (s : State) (m : Message) (health : LocalPausedInv s) (h : ValidatedDomain s) :
    ValidatedDomain (step s m).state := by
  intro r present active
  have frame := active_domain_frame s m health active
  rcases step_validation_delta s m with inherited | fresh
  · obtain ⟨old, before⟩ := inherited r present active
    rw [disposition_frame_checked s _ r.candidate r.dispositions frame]
    exact h r old before
  · obtain ⟨token, receipts, dispositions, commands, buffer, claim, hm, success⟩ := fresh
    subst m
    obtain ⟨old, previous, phase, policy, checked, empty, reseed, jobs, sameJobs, next⟩ :=
      step_validate_admission s token receipts dispositions commands buffer claim success
    have same : r = {old with dispositions := dispositions, patchBuffer := some buffer, rebuildClaim := some claim} :=
      Option.some.inj (present.symm.trans next)
    rw [same]
    change dispositionsOK (step s (.validate token receipts dispositions commands buffer claim)).state old.candidate dispositions = true
    rw [disposition_frame_checked s _ old.candidate dispositions frame]
    exact checked

theorem trace_validated_domain (s : State) (messages : List Message) (identity : CutIdentity s)
    (health : LocalPausedInv s) (h : ValidatedDomain s) : ValidatedDomain (trace s messages) := by
  induction messages generalizing s with
  | nil => exact h
  | cons m rest ih =>
    exact ih _ (step_cut_identity s m identity) (step_local_paused s m identity health) (step_validated_domain s m health h)

theorem bootstrap_validated_domain (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) (messages : List Message) :
    ValidatedDomain (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) := by
  apply trace_validated_domain _ messages
    (bootstrap_cut_identity binding artifact grants budget commit presentation generation ready idle policy jobsLeft)
    (bootstrap_local_paused binding artifact grants budget commit presentation generation ready idle policy jobsLeft)
  intro r present active
  simp [ValidatedPhase, bootstrap] at active

theorem checked_disposition_counts (s : State) (c : Candidate) (ds : List Disposition)
    (checked : dispositionsOK s c ds = true) :
    ds.length = (openOrigins s).length ∧
      ∀ id, id ∈ openOrigins s → (ds.filter fun d => d.origin == id).length = 1 := by
  simp only [dispositionsOK, Bool.and_eq_true, beq_iff_eq, List.all_eq_true] at checked
  exact checked.1

theorem checked_disposition_unique (s : State) (c : Candidate) (ds : List Disposition)
    (checked : dispositionsOK s c ds = true) (id : OriginId) (member : id ∈ openOrigins s) :
    ∃ d, (d ∈ ds ∧ d.origin = id) ∧ ∀ other, (other ∈ ds ∧ other.origin = id) → other = d := by
  have count := (checked_disposition_counts s c ds checked).2 id member
  obtain ⟨d, single⟩ := List.length_eq_one_iff.mp count
  have matched : d ∈ ds.filter (fun next => next.origin == id) := by rw [single]; simp
  obtain ⟨known, origin⟩ := List.mem_filter.mp matched
  refine ⟨d, ⟨known, by simpa only [beq_iff_eq] using origin⟩, ?_⟩
  intro other h
  have same : other ∈ ds.filter (fun next => next.origin == id) :=
    List.mem_filter.mpr ⟨h.1, by simp only [h.2, beq_self_eq_true]⟩
  rw [single] at same
  exact List.mem_singleton.mp same

def DispositionPermission (s : State) (c : Candidate) : Disposition → Prop
  | .orphan _ => True
  | .rebind id g => g ∈ c.grants ∧ ∃ o, o ∈ s.owned ∧ o.origin = id ∧ o.grant = g

theorem checked_disposition_permission (s : State) (c : Candidate) (ds : List Disposition)
    (checked : dispositionsOK s c ds = true) : ∀ d, d ∈ ds → DispositionPermission s c d := by
  simp only [dispositionsOK, Bool.and_eq_true, beq_iff_eq, List.all_eq_true] at checked
  intro d member
  have allowed := checked.2 d member
  cases d with
  | orphan id => trivial
  | rebind id g =>
    simpa only [DispositionPermission, Bool.and_eq_true, List.contains_iff_mem,
      List.any_eq_true, beq_iff_eq] using allowed

theorem checked_disposition_no_extra (s : State) (c : Candidate) (ds : List Disposition)
    (checked : dispositionsOK s c ds = true) (distinct : (openOrigins s).Nodup) :
    ∀ d, d ∈ ds → d.origin ∈ openOrigins s := by
  have covered : openOrigins s ⊆
      (ds.filter fun d => (openOrigins s).contains d.origin).map Disposition.origin := by
    intro id member
    obtain ⟨d, known, unique⟩ := checked_disposition_unique s c ds checked id member
    have included : (openOrigins s).contains d.origin = true := by
      simpa only [known.2] using (List.contains_iff_mem.mpr member)
    exact List.mem_map.mpr ⟨d, List.mem_filter.mpr ⟨known.1, included⟩, known.2⟩
  have lower := distinct.length_le_of_subset covered
  simp only [List.length_map] at lower
  have upper := List.length_filter_le (fun d : Disposition => (openOrigins s).contains d.origin) ds
  have cardinal := (checked_disposition_counts s c ds checked).1
  have equal : (ds.filter fun d => (openOrigins s).contains d.origin).length = ds.length := by omega
  have all := List.length_filter_eq_length_iff.mp equal
  intro d member
  exact List.contains_iff_mem.mp (all d member)

theorem open_origins_nodup (s : State) (h : Reservation.Lifecycle s.broker) : (openOrigins s).Nodup := by
  unfold openOrigins
  exact h.table_nodup.filter _

/-- Current model admission, not port receipt truth or a promise of delivery.
In particular a prior orphan decision may still bar a later delivery request. -/
structure CurrentDispositionAdequacy (s : State) (r : Reload) : Prop where
  cardinal : r.dispositions.length = (openOrigins s).length
  functional : ∀ id, id ∈ openOrigins s → (r.dispositions.filter fun d => d.origin == id).length = 1
  noExtra : ∀ d, d ∈ r.dispositions → d.origin ∈ openOrigins s
  permission : ∀ d, d ∈ r.dispositions → DispositionPermission s r.candidate d

theorem current_disposition_adequacy (s : State) (r : Reload)
    (checked : dispositionsOK s r.candidate r.dispositions = true) (distinct : (openOrigins s).Nodup) :
    CurrentDispositionAdequacy s r :=
  ⟨(checked_disposition_counts s r.candidate r.dispositions checked).1,
    (checked_disposition_counts s r.candidate r.dispositions checked).2,
    checked_disposition_no_extra s r.candidate r.dispositions checked distinct,
    checked_disposition_permission s r.candidate r.dispositions checked⟩

theorem bootstrap_current_dispositions (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) (r : Reload)
    (present : (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).reload = some r)
    (active : ValidatedPhase (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages)) :
    CurrentDispositionAdequacy (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) r :=
  current_disposition_adequacy _ r
    (bootstrap_validated_domain binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages r present active)
    (open_origins_nodup _ (Reservation.bootstrap_lifecycle binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages))

end LakeportSession.Supervisor.ActivationSafety
