import LakeportHost.Protocol

namespace Lakeport.Host.Renderer.Machine

open Protocol

inductive ResourceReason where
  | allocationExhausted
  | wireValueOutOfRange
  | identifierExhausted
  deriving Repr, DecidableEq

inductive TransportReject where
  | legacy (reason : Protocol.TransportReason)
  | wrongPhase | wrongAckPhase | wrongAckGeneration | wrongAckCommit
  | wrongRecoveryGeneration | retired
  deriving Repr, DecidableEq

inductive Outcome where
  | transportRejected (reason : TransportReject)
  | rendererResourceRejected (reason : ResourceReason)
  | replyTooLarge
  | noCommit (cause : NoCommitCause)
  | committed (commitId : CommitId)
  | presented (commitId : CommitId)
  | remounting (generation : Generation)
  | retired
  deriving Repr, DecidableEq

def Outcome.rejected : Outcome → Bool
  | .transportRejected _ | .rendererResourceRejected _ | .replyTooLarge => true
  | _ => false

/-- P owns all renderer state, including mounted tree, allocation and text records.
    The final adapter must construct prepared inputs from its trusted domain producer,
    admission, reconcile and emit. A wire peer cannot supply D or P. -/
structure State (D C P : Type) where
  domain : D
  replica : P
  epoch : Lakeport.Epoch
  commitId : CommitId
  generation : Generation
  phase : Phase
  held : Option (Held C)
  releasedThrough : CommitId
  nextTransportSeq : Nat
  remountAttempted : Bool
  undispatched : Option UndispatchedSummary
  deriving Repr

structure Envelope where
  epoch : Lakeport.Epoch
  transportSeq : Nat
  fits : Bool
  deriving Repr

inductive RecoveryReason where
  | hostInvariant
  deriving Repr, DecidableEq

inductive Payload (D C P : Type) where
  | preparedCommit (candidate : Except ResourceReason (D × P × List Host.Op × List C))
  | preparedNoCommit (cause : NoCommitCause) (replica : P) (ops : List Host.Op)
  | ack (generation : Generation) (commitId : CommitId)
  | preparedRecovery (reason : RecoveryReason) (generation : Generation)
      (remount : Except ResourceReason (P × List Host.Op))
  | presentationFailed (generation : Generation)
      (remount : Except ResourceReason (P × List Host.Op))
  | retire

structure Input (D C P : Type) where
  envelope : Envelope
  payload : Payload D C P

structure Issued (C : Type) where
  id : CommandId
  command : C
  deriving Repr, DecidableEq

structure Result (D C P : Type) where
  state : State D C P
  outcome : Outcome
  ops : List Host.Op := []
  issued : List (Issued C) := []
  deriving Repr

def reject (s : State D C P) (outcome : Outcome) : Result D C P :=
  ⟨s, outcome, [], []⟩

/-- The caller's fits result is a staged encoding/copy precondition. The
    codec and actual C reply-copy boundary require separate correspondence. -/
def deliver (old : State D C P) (proposed : Result D C P) (fits : Bool) :
    Result D C P :=
  if fits then proposed else reject old .replyTooLarge

def stamp (cid : CommitId) (cs : List C) : List (Issued C) :=
  (cs.zipIdx).map (fun (c, i) => ⟨⟨cid, i⟩, c⟩)

def summary (s : State D C P) : Option UndispatchedSummary :=
  s.held.map (fun h => ⟨h.commitId, h.commands.length⟩)

/-- A positive domain transaction increments the commit even for equal D. -/
def stageCommit (s : State D C P) (domain : D) (replica : P)
    (ops : List Host.Op) (commands : List C) : Result D C P :=
  let cid := s.commitId + 1
  let gen := s.generation + 1
  ⟨{s with domain := domain, replica := replica, commitId := cid, generation := gen, phase := .awaitAck gen, held := some ⟨cid, commands⟩, nextTransportSeq := s.nextTransportSeq + 1, remountAttempted := false, undispatched := none},
    .committed cid, ops, []⟩

/-- Observation-only replies retain D and commit ID. Corrective operations
    require their own ack, with an empty held application-command batch. -/
def stageNoCommit (s : State D C P) (cause : NoCommitCause)
    (replica : P) (ops : List Host.Op) : Result D C P :=
  if ops.isEmpty then
    ⟨{s with replica := replica, nextTransportSeq := s.nextTransportSeq + 1, remountAttempted := false, undispatched := none},
      .noCommit cause, [], []⟩
  else
    let gen := s.generation + 1
    ⟨{s with replica := replica, generation := gen, phase := .awaitAck gen, held := some ⟨s.commitId, []⟩, nextTransportSeq := s.nextTransportSeq + 1, remountAttempted := false, undispatched := none},
      .noCommit cause, ops, []⟩

def stageAck (s : State D C P) (h : Held C) : Result D C P :=
  ⟨{s with phase := .idle, held := none, releasedThrough := max s.releasedThrough h.commitId, remountAttempted := false, nextTransportSeq := s.nextTransportSeq + 1, undispatched := none},
    .presented h.commitId, [], stamp h.commitId h.commands⟩

/-- Presentation-only recovery has no application-command batch to release. -/
def stageAckEmpty (s : State D C P) : Result D C P :=
  ⟨{s with phase := .idle, held := none, remountAttempted := false, nextTransportSeq := s.nextTransportSeq + 1, undispatched := none},
    .presented s.commitId, [], []⟩

def stageRemount (s : State D C P) (replica : P)
    (ops : List Host.Op) : Result D C P :=
  let gen := s.generation + 1
  ⟨{s with replica := replica, generation := gen, phase := .awaitRemountAck gen, remountAttempted := true, nextTransportSeq := s.nextTransportSeq + 1, undispatched := none},
    .remounting gen, ops, []⟩

def stageRetire (s : State D C P) : Result D C P :=
  ⟨{s with phase := .retired, held := none, undispatched := summary s, nextTransportSeq := s.nextTransportSeq + 1},
    .retired, [], []⟩

/-- Accepted nonretirement stages clear stale retirement diagnostics even for
    arbitrary old states. No new state or caller invariant is required. -/
theorem stageCommit_undispatched (s : State D C P) (d : D) (r : P)
    (ops : List Host.Op) (commands : List C) :
    (stageCommit s d r ops commands).state.undispatched = none := rfl
theorem stageNoCommit_undispatched (s : State D C P) (cause : NoCommitCause)
    (r : P) (ops : List Host.Op) : (stageNoCommit s cause r ops).state.undispatched = none := by
  cases ops <;> rfl
theorem stageAck_undispatched (s : State D C P) (held : Held C) :
    (stageAck s held).state.undispatched = none := rfl
theorem stageAckEmpty_undispatched (s : State D C P) :
    (stageAckEmpty s).state.undispatched = none := rfl
theorem stageRemount_undispatched (s : State D C P) (r : P) (ops : List Host.Op) :
    (stageRemount s r ops).state.undispatched = none := rfl
theorem stageRetire_undispatched (s : State D C P) :
    (stageRetire s).state.undispatched = summary s := rfl

/-- Internal adapter input. Each accepted proposal is staged before deliver. -/
def preparePayload (s : State D C P) (p : Payload D C P) :
    Except Outcome (Result D C P) :=
  match p with
  | .preparedCommit candidate =>
      if s.phase != .idle then .error (.transportRejected .wrongPhase)
      else match candidate with
        | .error reason => .error (.rendererResourceRejected reason)
        | .ok (d, r, ops, commands) => .ok (stageCommit s d r ops commands)
  | .preparedNoCommit cause replica ops =>
      if s.phase != .idle then .error (.transportRejected .wrongPhase)
      else .ok (stageNoCommit s cause replica ops)
  | .ack gen cid =>
      match s.phase with
      | .awaitAck expected =>
          if gen != expected || gen != s.generation then
            .error (.transportRejected .wrongAckGeneration)
          else if cid != s.commitId then
            .error (.transportRejected .wrongAckCommit)
          else match s.held with
            | none => .error (.transportRejected .wrongAckCommit)
            | some h =>
                if h.commitId != cid then .error (.transportRejected .wrongAckCommit)
                else .ok (stageAck s h)
      | .awaitRemountAck expected =>
          if gen != expected || gen != s.generation then
            .error (.transportRejected .wrongAckGeneration)
          else if cid != s.commitId then
            .error (.transportRejected .wrongAckCommit)
          else match s.held with
            | none => .ok (stageAckEmpty s)
            | some h =>
                if h.commitId != cid then .error (.transportRejected .wrongAckCommit)
                else .ok (stageAck s h)
      | _ => .error (.transportRejected .wrongAckPhase)
  | .preparedRecovery _ gen remount =>
      if s.phase != .idle then .error (.transportRejected .wrongPhase)
      else if gen != s.generation then .error (.transportRejected .wrongRecoveryGeneration)
      else match remount with
        | .error reason => .error (.rendererResourceRejected reason)
        | .ok (replica, ops) => .ok (stageRemount s replica ops)
  | .presentationFailed gen remount =>
      match s.phase with
      | .awaitAck expected =>
          if gen != expected || gen != s.generation then
            .error (.transportRejected .wrongAckGeneration)
          else match remount with
            | .error reason => .error (.rendererResourceRejected reason)
            | .ok (replica, ops) => .ok (stageRemount s replica ops)
      | .awaitRemountAck expected =>
          if gen != expected || gen != s.generation then
            .error (.transportRejected .wrongAckGeneration)
          else .ok (stageRetire s)
      | _ => .error (.transportRejected .wrongAckPhase)
  | .retire => .ok (stageRetire s)

/-- Actual accepted payloads earn summary coherence, including when the prior
    state's diagnostic was stale. Rejections still retain their exact old state. -/
theorem preparePayload_undispatched (s : State D C P) (payload : Payload D C P)
    (result : Result D C P) (done : preparePayload s payload = .ok result)
    (nonretired : result.state.phase ≠ .retired) : result.state.undispatched = none := by
  cases payload <;> dsimp only [preparePayload] at done
  all_goals repeat' first | split at done | contradiction
  all_goals cases done
  all_goals first
    | exact stageNoCommit_undispatched _ _ _ _
    | simp_all [stageCommit,stageAck,stageAckEmpty,stageRemount,stageRetire]

def prepare (s : State D C P) (i : Input D C P) :
    Except Outcome (Result D C P) :=
  if s.phase == .retired then .error (.transportRejected .retired)
  else if i.envelope.epoch != s.epoch then
    .error (.transportRejected (.legacy .epoch))
  else if i.envelope.transportSeq != s.nextTransportSeq then
    .error (.transportRejected (.legacy .sequence))
  else preparePayload s i.payload

/-- Final public transition. The capacity gate follows all pure staging and
    preserves exact old state on every rejected frame. -/
def step (s : State D C P) (i : Input D C P) : Result D C P :=
  match prepare s i with
  | .error outcome => reject s outcome
  | .ok proposed => deliver s proposed i.envelope.fits

/-- Invariant over actual machine state, not over a detached watermark helper. -/
def Invariant (s : State D C P) : Prop :=
  s.releasedThrough ≤ s.commitId ∧
  (∀ h, s.held = some h → h.commitId = s.commitId ∧
    (h.commands ≠ [] → s.releasedThrough < h.commitId)) ∧
  (match s.phase with
   | .idle | .retired => s.held = none
   | .awaitAck g => g = s.generation ∧ ∃ h, s.held = some h
   | .awaitRemountAck g => g = s.generation) ∧
  (s.phase = .awaitRemountAck s.generation → s.remountAttempted = true) ∧
  (s.phase = .awaitAck s.generation → s.remountAttempted = false)

theorem stageCommit_invariant (s : State D C P) (d : D) (r : P)
    (ops : List Host.Op) (commands : List C)
    (h : Invariant s) : Invariant (stageCommit s d r ops commands).state := by
  rcases h with ⟨hwater, _, _, _, _⟩
  simp only [stageCommit, Invariant]
  constructor
  · exact Nat.le_trans hwater (Nat.le_succ _)
  constructor
  · intro x hx
    simp at hx
    subst x
    constructor
    · rfl
    · intro hn
      exact Nat.lt_succ_of_le hwater
  constructor
  · simp
  constructor
  · intro impossible
    cases impossible
  · intro _
    trivial

theorem stageNoCommit_invariant (s : State D C P)
    (cause : NoCommitCause) (r : P) (ops : List Host.Op)
    (h : Invariant s) (hidle : s.phase = .idle) :
    Invariant (stageNoCommit s cause r ops).state := by
  rcases h with ⟨hwater, hheld, hphase, hremount, hawflag⟩
  have hnone : s.held = none := by simpa [hidle] using hphase
  unfold stageNoCommit
  split
  · simp [Invariant, hidle, hnone, hwater]
  · simp [Invariant, hwater]

theorem stageAck_invariant (s : State D C P) (held : Held C)
    (h : Invariant s) (hcid : held.commitId = s.commitId) :
    Invariant (stageAck s held).state := by
  have hwater := h.1
  simp [stageAck, Invariant, hcid, Nat.max_eq_right hwater]

theorem stageAckEmpty_invariant (s : State D C P) (h : Invariant s) :
    Invariant (stageAckEmpty s).state := by
  simp [stageAckEmpty, Invariant, h.1]

theorem stageRemount_invariant (s : State D C P) (r : P)
    (ops : List Host.Op) (h : Invariant s) :
    Invariant (stageRemount s r ops).state := by
  rcases h with ⟨hwater, hheld, _, _, _⟩
  simpa [stageRemount, Invariant, hwater] using hheld

theorem stageRetire_invariant (s : State D C P) (h : Invariant s) :
    Invariant (stageRetire s).state := by
  simp [stageRetire, Invariant, h.1]

theorem stageNoCommit_keeps_domain_commit (s : State D C P)
    (cause : NoCommitCause) (r : P) (ops : List Host.Op) :
    (stageNoCommit s cause r ops).state.domain = s.domain ∧
    (stageNoCommit s cause r ops).state.commitId = s.commitId ∧
    (stageNoCommit s cause r ops).issued = [] := by
  unfold stageNoCommit
  split <;> simp

theorem stageCommit_no_commands (s : State D C P) (d : D) (r : P)
    (ops : List Host.Op) (commands : List C) :
    (stageCommit s d r ops commands).issued = [] := rfl

theorem stageAckEmpty_no_release (s : State D C P) :
    (stageAckEmpty s).state.held = none ∧
    (stageAckEmpty s).state.releasedThrough = s.releasedThrough ∧
    (stageAckEmpty s).issued = [] := by
  simp [stageAckEmpty]

theorem stageRemount_keeps_domain_commit (s : State D C P) (r : P)
    (ops : List Host.Op) :
    (stageRemount s r ops).state.domain = s.domain ∧
    (stageRemount s r ops).state.commitId = s.commitId ∧
    (stageRemount s r ops).issued = [] := by
  simp [stageRemount]

theorem stageRemount_no_commands (s : State D C P) (r : P)
    (ops : List Host.Op) : (stageRemount s r ops).issued = [] := rfl

theorem preparePayload_invariant (s : State D C P) (p : Payload D C P)
    (r : Result D C P) (h : Invariant s)
    (hp : preparePayload s p = .ok r) : Invariant r.state := by
  cases p with
  | preparedCommit candidate =>
      simp only [preparePayload] at hp
      split at hp
      · simp at hp
      · rename_i hidle
        cases candidate with
        | error reason => simp at hp
        | ok data =>
          obtain ⟨d, replica, ops, commands⟩ := data
          simp at hp
          cases hp
          exact stageCommit_invariant s d replica ops commands h
  | preparedNoCommit cause replica ops =>
      simp only [preparePayload] at hp
      split at hp
      · simp at hp
      · rename_i hidle
        simp at hp
        cases hp
        exact stageNoCommit_invariant s cause replica ops h (by simpa using hidle)
  | ack gen cid =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      all_goals
        split at hp <;> try simp at hp
        split at hp <;> try simp at hp
        cases hh : s.held with
        | none =>
            simp [hh] at hp <;> cases hp <;> exact stageAckEmpty_invariant s h
        | some held =>
            simp [hh] at hp
            split at hp <;> try simp at hp
            cases hp
            apply stageAck_invariant s held h
            simp_all
  | preparedRecovery reason gen remount =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      split at hp <;> try simp at hp
      cases remount with
      | error resource => simp at hp
      | ok data =>
        obtain ⟨replica, ops⟩ := data
        simp at hp
        cases hp
        exact stageRemount_invariant s replica ops h
  | presentationFailed gen remount =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      · split at hp <;> try simp at hp
        cases remount with
        | error reason => simp at hp
        | ok data =>
          obtain ⟨replica, ops⟩ := data
          simp at hp
          cases hp
          exact stageRemount_invariant s replica ops h
      · split at hp <;> try simp at hp
        cases hp
        exact stageRetire_invariant s h
  | retire =>
      simp [preparePayload] at hp
      cases hp
      exact stageRetire_invariant s h

theorem preparePayload_watermark (s : State D C P) (p : Payload D C P)
    (r : Result D C P) (hp : preparePayload s p = .ok r) :
    s.releasedThrough ≤ r.state.releasedThrough := by
  cases p with
  | preparedCommit candidate =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      cases candidate with
      | error reason => simp at hp
      | ok data =>
        obtain ⟨d, replica, ops, commands⟩ := data
        simp at hp
        cases hp
        simp [stageCommit]
  | preparedNoCommit cause replica ops =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      cases hp
      simp [stageNoCommit]
      split <;> simp
  | ack gen cid =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      all_goals
        split at hp <;> try simp at hp
        split at hp <;> try simp at hp
        cases hh : s.held with
        | none =>
            simp [hh] at hp <;> cases hp <;> simp [stageAckEmpty]
        | some held =>
            simp [hh] at hp
            split at hp <;> try simp at hp
            cases hp
            simp [stageAck, Nat.le_max_left]
  | preparedRecovery reason gen remount =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      split at hp <;> try simp at hp
      cases remount with
      | error resource => simp at hp
      | ok data =>
        obtain ⟨replica, ops⟩ := data
        simp at hp
        cases hp
        simp [stageRemount]
  | presentationFailed gen remount =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      · split at hp <;> try simp at hp
        cases remount with
        | error reason => simp at hp
        | ok data =>
          obtain ⟨replica, ops⟩ := data
          simp at hp
          cases hp
          simp [stageRemount]
      · split at hp <;> try simp at hp
        cases hp
        simp [stageRetire]
  | retire =>
      simp [preparePayload] at hp
      cases hp
      simp [stageRetire]

theorem preparePayload_issued_only_ack (s : State D C P) (p : Payload D C P)
    (r : Result D C P) (hp : preparePayload s p = .ok r)
    (hn : r.issued ≠ []) :
    ∃ gen cid held, p = .ack gen cid ∧ s.held = some held ∧
      held.commitId = cid ∧ cid = s.commitId ∧
      r.outcome = .presented cid ∧
      r.issued = stamp cid held.commands ∧
      r.state.held = none ∧ r.state.phase = .idle ∧
      r.state.releasedThrough = max s.releasedThrough cid := by
  cases p with
  | preparedCommit candidate =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      cases candidate with
      | error reason => simp at hp
      | ok data =>
        obtain ⟨d, replica, ops, commands⟩ := data
        simp at hp
        cases hp
        simp [stageCommit] at hn
  | preparedNoCommit cause replica ops =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      cases hp
      simp [stageNoCommit] at hn
      split at hn <;> simp at hn
  | ack gen cid =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      all_goals
        split at hp <;> try simp at hp
        split at hp <;> try simp at hp
        cases hh : s.held with
        | none =>
            simp [hh] at hp <;> cases hp <;> simp [stageAckEmpty] at hn
        | some held =>
            simp [hh] at hp
            split at hp <;> try simp at hp
            cases hp
            rename_i hcid heldValue
            exact ⟨gen, cid, held, rfl, rfl, by simp_all, by simp_all,
              by simp [stageAck, *], by simp [stageAck, *],
              by simp [stageAck], by simp [stageAck], by simpa [stageAck] using congrArg (max s.releasedThrough) heldValue⟩
  | preparedRecovery reason gen remount =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      split at hp <;> try simp at hp
      cases remount with
      | error resource => simp at hp
      | ok data =>
        obtain ⟨replica, ops⟩ := data
        simp at hp
        cases hp
        simp [stageRemount] at hn
  | presentationFailed gen remount =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      · split at hp <;> try simp at hp
        cases remount with
        | error reason => simp at hp
        | ok data =>
          obtain ⟨replica, ops⟩ := data
          simp at hp
          cases hp
          simp [stageRemount] at hn
      · split at hp <;> try simp at hp
        cases hp
        simp [stageRetire] at hn
  | retire =>
      simp [preparePayload] at hp
      cases hp
      simp [stageRetire] at hn

theorem prepare_issued_only_ack (s : State D C P) (i : Input D C P)
    (r : Result D C P) (hp : prepare s i = .ok r)
    (hn : r.issued ≠ []) :
    ∃ gen cid held, i.payload = .ack gen cid ∧ s.held = some held ∧
      held.commitId = cid ∧ cid = s.commitId ∧
      r.outcome = .presented cid ∧
      r.issued = stamp cid held.commands ∧
      r.state.held = none ∧ r.state.phase = .idle ∧
      r.state.releasedThrough = max s.releasedThrough cid := by
  unfold prepare at hp
  split at hp <;> try simp at hp
  split at hp <;> try simp at hp
  split at hp <;> try simp at hp
  exact preparePayload_issued_only_ack s i.payload r hp hn

theorem prepare_watermark (s : State D C P) (i : Input D C P)
    (r : Result D C P) (hp : prepare s i = .ok r) :
    s.releasedThrough ≤ r.state.releasedThrough := by
  unfold prepare at hp
  split at hp <;> try simp at hp
  split at hp <;> try simp at hp
  split at hp <;> try simp at hp
  exact preparePayload_watermark s i.payload r hp

theorem preparePayload_success_accepted (s : State D C P) (p : Payload D C P)
    (r : Result D C P) (hp : preparePayload s p = .ok r) :
    r.outcome.rejected = false := by
  cases p with
  | preparedCommit candidate =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      cases candidate with
      | error reason => simp at hp
      | ok data =>
        obtain ⟨d, replica, ops, commands⟩ := data
        simp at hp
        cases hp
        simp [stageCommit, Outcome.rejected]
  | preparedNoCommit cause replica ops =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      cases hp
      unfold stageNoCommit
      split <;> simp [Outcome.rejected]
  | ack gen cid =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      all_goals
        split at hp <;> try simp at hp
        split at hp <;> try simp at hp
        cases hh : s.held with
        | none =>
            simp [hh] at hp <;> cases hp <;> simp [stageAckEmpty, Outcome.rejected]
        | some held =>
            simp [hh] at hp
            split at hp <;> try simp at hp
            cases hp
            simp [stageAck, Outcome.rejected]
  | preparedRecovery reason gen remount =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      split at hp <;> try simp at hp
      cases remount with
      | error resource => simp at hp
      | ok data =>
        obtain ⟨replica, ops⟩ := data
        simp at hp
        cases hp
        simp [stageRemount, Outcome.rejected]
  | presentationFailed gen remount =>
      simp only [preparePayload] at hp
      split at hp <;> try simp at hp
      · split at hp <;> try simp at hp
        cases remount with
        | error reason => simp at hp
        | ok data =>
          obtain ⟨replica, ops⟩ := data
          simp at hp
          cases hp
          simp [stageRemount, Outcome.rejected]
      · split at hp <;> try simp at hp
        cases hp
        simp [stageRetire, Outcome.rejected]
  | retire =>
      simp [preparePayload] at hp
      cases hp
      simp [stageRetire, Outcome.rejected]

theorem prepare_success_accepted (s : State D C P) (i : Input D C P)
    (r : Result D C P) (hp : prepare s i = .ok r) :
    r.outcome.rejected = false := by
  unfold prepare at hp
  split at hp <;> try simp at hp
  split at hp <;> try simp at hp
  split at hp <;> try simp at hp
  exact preparePayload_success_accepted s i.payload r hp

theorem prepare_invariant (s : State D C P) (i : Input D C P)
    (r : Result D C P) (h : Invariant s)
    (hp : prepare s i = .ok r) : Invariant r.state := by
  unfold prepare at hp
  split at hp <;> try simp at hp
  split at hp <;> try simp at hp
  split at hp <;> try simp at hp
  exact preparePayload_invariant s i.payload r h hp

theorem step_invariant (s : State D C P) (i : Input D C P)
    (h : Invariant s) : Invariant (step s i).state := by
  unfold step
  split
  · simp [reject, h]
  · rename_i r hp
    cases hf : i.envelope.fits
    · simp [deliver, reject, h]
    · simpa [deliver, hf] using prepare_invariant s i r h hp

theorem reject_exact_old (s : State D C P) (reason : Outcome) :
    (reject s reason).state = s ∧ (reject s reason).ops = [] ∧
    (reject s reason).issued = [] := by
  simp [reject]

theorem deliver_oversize (s : State D C P) (candidate : Result D C P) :
    (deliver s candidate false).state = s ∧
    (deliver s candidate false).outcome = .replyTooLarge ∧
    (deliver s candidate false).ops = [] ∧
    (deliver s candidate false).issued = [] := by
  simp [deliver, reject]

theorem step_watermark_mono (s : State D C P) (i : Input D C P) :
    s.releasedThrough ≤ (step s i).state.releasedThrough := by
  unfold step
  split
  · simp [reject]
  · rename_i r hp
    cases hf : i.envelope.fits
    · simp [deliver, reject]
    · simpa [deliver, hf] using prepare_watermark s i r hp

theorem step_issued_only_matching_ack (s : State D C P) (i : Input D C P)
    (hn : (step s i).issued ≠ []) :
    ∃ gen cid held, i.payload = .ack gen cid ∧ s.held = some held ∧
      held.commitId = cid ∧ cid = s.commitId ∧
      (step s i).outcome = .presented cid ∧
      (step s i).issued = stamp cid held.commands ∧
      (step s i).state.held = none ∧ (step s i).state.phase = .idle ∧
      (step s i).state.releasedThrough = max s.releasedThrough cid := by
  unfold step at *
  split at hn
  · simp [reject] at hn
  · rename_i r hp
    cases hf : i.envelope.fits
    · simp [deliver, hf, reject] at hn
    · have hs := prepare_issued_only_ack s i r hp (by simpa [deliver, hf] using hn)
      simpa [deliver, hf] using hs

theorem step_issued_fresh_commit (s : State D C P)
    (i : Input D C P) (hinv : Invariant s)
    (hn : (step s i).issued ≠ []) :
    s.releasedThrough < s.commitId := by
  rcases step_issued_only_matching_ack s i hn with
    ⟨_, cid, held, _, hheld, hcid, hcurrent, _, histamp, _, _, _⟩
  have hcommands : held.commands ≠ [] := by
    intro he
    simp [he, stamp] at histamp
    exact hn histamp
  exact hcurrent ▸ hcid ▸ (hinv.2.1 held hheld).2 hcommands

theorem prepare_noCommit_keeps_domain_commit (s : State D C P)
    (e : Envelope) (cause : NoCommitCause) (replica : P)
    (ops : List Host.Op) (r : Result D C P)
    (hp : prepare s ⟨e, .preparedNoCommit cause replica ops⟩ = .ok r) :
    r.state.domain = s.domain ∧ r.state.commitId = s.commitId ∧
    r.issued = [] := by
  unfold prepare at hp
  split at hp <;> try simp at hp
  split at hp <;> try simp at hp
  split at hp <;> try simp at hp
  simp only [preparePayload] at hp
  split at hp <;> try simp at hp
  cases hp
  exact stageNoCommit_keeps_domain_commit s cause replica ops

theorem step_preparedNoCommit_keeps_domain_commit (s : State D C P)
    (e : Envelope) (cause : NoCommitCause) (replica : P)
    (ops : List Host.Op) :
    let r := step s ⟨e, .preparedNoCommit cause replica ops⟩
    r.state.domain = s.domain ∧ r.state.commitId = s.commitId ∧
    r.issued = [] := by
  simp only
  unfold step
  split
  · simp [reject]
  · rename_i r hp
    cases hf : e.fits
    · simp [deliver, reject]
    · simpa [deliver, hf] using
        prepare_noCommit_keeps_domain_commit s e cause replica ops r hp

theorem stamp_ids (cid : CommitId) (commands : List C) :
    (stamp cid commands).map (·.id) =
      (List.range' 0 commands.length).map (fun index => CommandId.mk cid index) := by
  rw [← List.zipIdx_map_snd 0 commands]
  simp only [stamp, List.map_map]
  rfl

theorem stamp_ids_nodup (cid : CommitId) (commands : List C) :
    ((stamp cid commands).map (·.id)).Nodup := by
  rw [stamp_ids, List.nodup_iff_pairwise_ne]
  have h := List.nodup_range' (s := 0) (n := commands.length)
  rw [List.nodup_iff_pairwise_ne] at h
  apply h.map
  intro a b hab heq
  exact hab (congrArg CommandId.index heq)

theorem idle_recovery_accept (s : State D C P) (r : P)
    (ops : List Host.Op) (hphase : s.phase = .idle) :
    step s ⟨⟨s.epoch, s.nextTransportSeq, true⟩,
      .preparedRecovery .hostInvariant s.generation (.ok (r, ops))⟩ =
        stageRemount s r ops := by
  simp [step, prepare, preparePayload, hphase, deliver]

theorem stale_recovery_exact_old (s : State D C P)
    (gen : Generation) (remount : Except ResourceReason (P × List Host.Op))
    (hphase : s.phase = .idle) (hgen : gen ≠ s.generation) :
    step s ⟨⟨s.epoch, s.nextTransportSeq, true⟩,
      .preparedRecovery .hostInvariant gen remount⟩ =
        reject s (.transportRejected .wrongRecoveryGeneration) := by
  simp [step, prepare, preparePayload, hphase, hgen]

theorem stale_presentation_remount_exact_old (s : State D C P)
    (gen : Generation) (remount : Except ResourceReason (P × List Host.Op))
    (hphase : s.phase = .awaitRemountAck s.generation)
    (hgen : gen ≠ s.generation) :
    step s ⟨⟨s.epoch, s.nextTransportSeq, true⟩,
      .presentationFailed gen remount⟩ =
        reject s (.transportRejected .wrongAckGeneration) := by
  simp [step, prepare, preparePayload, hphase, hgen]

theorem idle_recovery_ack_empty (s : State D C P)
    (hphase : s.phase = .awaitRemountAck s.generation)
    (hheld : s.held = none) :
    step s ⟨⟨s.epoch, s.nextTransportSeq, true⟩,
      .ack s.generation s.commitId⟩ = stageAckEmpty s := by
  simp [step, prepare, preparePayload, hphase, hheld, deliver]

theorem step_no_immediate_reissue (s : State D C P)
    (first second : Input D C P) (h : (step s first).issued ≠ []) :
    (step (step s first).state second).issued = [] := by
  have hs := step_issued_only_matching_ack s first h
  rcases hs with ⟨gen, cid, held, _, _, _, _, _, _, hnone, _, _⟩
  by_cases hn : (step (step s first).state second).issued = []
  · exact hn
  · have next := step_issued_only_matching_ack (step s first).state second hn
    rcases next with ⟨_, _, heldNext, _, hheld, _, _, _, _, _, _, _⟩
    rw [hnone] at hheld
    cases hheld

theorem step_rejected_exact_old (s : State D C P) (i : Input D C P)
    (h : (step s i).outcome.rejected = true) :
    (step s i).state = s ∧ (step s i).ops = [] ∧
    (step s i).issued = [] := by
  unfold step at *
  split at h
  · simp [reject]
  · rename_i r hp
    cases hf : i.envelope.fits
    · simp [deliver, reject]
    · have ha := prepare_success_accepted s i r hp
      simp [deliver, hf, ha] at h

theorem prepare_error_exact_old (s : State D C P) (i : Input D C P)
    (reason : Outcome) (h : prepare s i = .error reason) :
    (step s i).state = s ∧ (step s i).outcome = reason ∧
    (step s i).ops = [] ∧ (step s i).issued = [] := by
  simp [step, h, reject]

theorem step_oversize_exact_old (s : State D C P) (i : Input D C P)
    (h : i.envelope.fits = false) :
    (step s i).state = s ∧ (step s i).ops = [] ∧
    (step s i).issued = [] := by
  unfold step
  split
  · simp [reject]
  · simp [deliver, h, reject]

theorem stageAck_clear_once (s : State D C P) (held : Held C) :
    (stageAck s held).state.phase = .idle ∧
    (stageAck s held).state.held = none ∧
    (stageAck s held).issued = stamp held.commitId held.commands := by
  simp [stageAck]

theorem step_issued_ids_nodup (s : State D C P) (i : Input D C P) :
    ((step s i).issued.map (·.id)).Nodup := by
  by_cases hn : (step s i).issued = []
  · simp [hn]
  · rcases step_issued_only_matching_ack s i hn with
      ⟨_, cid, held, _, _, _, _, _, histamp, _, _, _⟩
    rw [histamp]
    exact stamp_ids_nodup cid held.commands

theorem step_issued_id_commit (s : State D C P) (i : Input D C P)
    (id : CommandId) (hm : id ∈ (step s i).issued.map (·.id)) :
    id.commitId = s.commitId := by
  have hn : (step s i).issued ≠ [] := by
    intro he
    simp [he] at hm
  rcases step_issued_only_matching_ack s i hn with
    ⟨_, cid, held, _, _, _, hcurrent, _, histamp, _, _, _⟩
  rw [histamp, stamp_ids] at hm
  rcases List.mem_map.mp hm with ⟨index, _, hid⟩
  cases hid
  exact hcurrent

theorem step_issued_watermark (s : State D C P) (i : Input D C P)
    (h : Invariant s) (hn : (step s i).issued ≠ []) :
    (step s i).state.releasedThrough = s.commitId := by
  rcases step_issued_only_matching_ack s i hn with
    ⟨_, cid, _, _, _, _, hcid, _, _, _, _, hwm⟩
  rw [hwm, hcid]
  exact Nat.max_eq_right h.1

def runTrace (s : State D C P) (inputs : List (Input D C P)) :
    State D C P × List CommandId :=
  match inputs with
  | [] => (s, [])
  | i :: rest =>
      let r := step s i
      let tail := runTrace r.state rest
      (tail.1, r.issued.map (·.id) ++ tail.2)

theorem runTrace_invariant (s : State D C P) (inputs : List (Input D C P))
    (h : Invariant s) : Invariant (runTrace s inputs).1 := by
  induction inputs generalizing s with
  | nil => simpa [runTrace] using h
  | cons i rest ih =>
      simp only [runTrace]
      exact ih (step s i).state (step_invariant s i h)

theorem runTrace_watermark (s : State D C P) (inputs : List (Input D C P)) :
    s.releasedThrough ≤ (runTrace s inputs).1.releasedThrough := by
  induction inputs generalizing s with
  | nil => simp [runTrace]
  | cons i rest ih =>
      simp only [runTrace]
      exact Nat.le_trans (step_watermark_mono s i) (ih (step s i).state)

theorem runTrace_id_bounds (s : State D C P)
    (inputs : List (Input D C P)) (h : Invariant s)
    (id : CommandId) (hm : id ∈ (runTrace s inputs).2) :
    s.releasedThrough < id.commitId ∧
      id.commitId ≤ (runTrace s inputs).1.releasedThrough := by
  induction inputs generalizing s with
  | nil => simp [runTrace] at hm
  | cons i rest ih =>
      simp only [runTrace] at hm ⊢
      let r := step s i
      have hr : Invariant r.state := step_invariant s i h
      have htail := runTrace_watermark r.state rest
      rcases List.mem_append.mp hm with hfirst | hlater
      · have hn : r.issued ≠ [] := by
          intro he
          simp [r, he] at hfirst
        have hid : id.commitId = s.commitId := step_issued_id_commit s i id hfirst
        have hfresh := step_issued_fresh_commit s i h hn
        have hw : r.state.releasedThrough = s.commitId := step_issued_watermark s i h hn
        constructor
        · simpa [hid] using hfresh
        · rw [hid, ← hw]
          exact htail
      · have hb := ih r.state hr hlater
        exact ⟨Nat.lt_of_le_of_lt (step_watermark_mono s i) hb.1, hb.2⟩

theorem runTrace_commandIds_nodup (s : State D C P)
    (inputs : List (Input D C P)) (h : Invariant s) :
    (runTrace s inputs).2.Nodup := by
  induction inputs generalizing s with
  | nil => simp [runTrace]
  | cons i rest ih =>
      simp only [runTrace]
      rw [List.nodup_append]
      refine ⟨step_issued_ids_nodup s i,
        ih (step s i).state (step_invariant s i h), ?_⟩
      intro a ha b hb hab
      have hn : (step s i).issued ≠ [] := by
        intro he
        simp [he] at ha
      have haCid := step_issued_id_commit s i a ha
      have hbBound := runTrace_id_bounds (step s i).state rest
        (step_invariant s i h) b hb
      have hreleased := step_issued_watermark s i h hn
      have hlt : a.commitId < b.commitId := by
        rw [haCid, ← hreleased]
        exact hbBound.1
      have heq : a.commitId = b.commitId := congrArg CommandId.commitId hab
      exact Nat.ne_of_lt hlt heq

theorem retired_absorbing (s : State D C P) (i : Input D C P)
    (h : s.phase = .retired) :
    (step s i).state = s ∧ (step s i).ops = [] ∧
    (step s i).issued = [] := by
  simp [step, prepare, h, reject]

end Lakeport.Host.Renderer.Machine
