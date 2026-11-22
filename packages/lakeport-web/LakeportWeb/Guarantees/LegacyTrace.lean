import LakeportWeb.Session2.Legacy
import LakeportWeb.Session2.TracePositions
import LakeportWeb.Session2.DecisionLaws
import LakeportWeb.Guarantees.FixedRefusal
namespace Lakeport.Web.Guarantees.LegacyTrace
open Session2 Host Host.Protocol Host.Renderer Signals DataCodec

section Consumer
variable (consumer : Reference.Consumer D E F C X)
variable (image : Host.Protocol.CommandId → C → Except CE Bytes) (decode : Nat → Bytes → Except IE X)
variable (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
local notation "S" => Legacy.specification consumer image decode descriptor profile fuel mode

/-- Universal actual Legacy execution embedding, including all original calls and verdicts.
    Domain is the actual checked Legacy.Domain; command IDs and final machine agree exactly. -/
theorem execution (initial : State S) (position : Nat) (calls : List Invocation) :
    let result := runCalls S initial position calls
    let projected := projectCalls S result.2
    projectedRun (traceSeed initial projected) projected =
      (erasedMachine result.1, issuedIds result.2) :=
  runCalls_projection S initial position calls

theorem commands_once (initial : State S) (position : Nat) (calls : List Invocation) :
    (issuedIds (runCalls S initial position calls).2).Nodup :=
  runCalls_commandIds_nodup S initial position calls

/-- No request disappears from the actual history, including rejected/preflight calls. -/
theorem positions (initial : State S) (position : Nat) (calls : List Invocation) :
    ((runCalls S initial position calls).2.map (·.position)) = List.range' position calls.length :=
  runCalls_positions S initial position calls
end Consumer

/-- Complete no-commit machine transition, including corrective operations.
    No assumption that a denied input has no text correction is introduced. -/
theorem noCommit_conservation (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord)
    (exactRecords : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (cause : NoCommitCause)
    (metadata : Option Meta) (consumed : Bool) (candidate : Session2.Prepared spec)
    (done : prepareNoCommit spec old records exactRecords consistent idle seq cause metadata consumed = .prepared candidate) :
    candidate.next.machine.domain = old.machine.domain ∧
    candidate.next.machine.commitId = old.machine.commitId ∧
    candidate.next.machine.nextTransportSeq = old.machine.nextTransportSeq + 1 ∧
    candidate.inputConsumed = consumed ∧ candidate.presented = [] ∧
    candidate.outcome = .noCommit cause ∧
    candidate.next.machine.generation = (if candidate.ops.isEmpty then old.machine.generation else old.machine.generation+1) ∧
    candidate.next.machine.phase = (if candidate.ops.isEmpty then old.machine.phase else .awaitAck (old.machine.generation+1)) := by
  dsimp only [prepareNoCommit] at done
  split at done
  · unfold rendererFailure at done
    split at done <;> contradiction
  · cases done
    simp only [prepared, noCommitReady]
    unfold Machine.stageNoCommit
    split <;> simp_all

/-- Every installed no-commit decision conserves application state and advances transport;
    holds for every actual metadata cause and every corrective frame shape. -/
theorem consumed_conservation (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord)
    (exactRecords : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (metadata : Meta) (candidate : Session2.Prepared spec)
    (done : prepareDecision spec old records exactRecords consistent idle seq kind
      (.consumedNoCommit metadata) = .prepared candidate) :
    candidate.next.machine.domain = old.machine.domain ∧
    candidate.next.machine.commitId = old.machine.commitId ∧
    candidate.next.machine.nextTransportSeq = old.machine.nextTransportSeq+1 ∧
    candidate.inputConsumed = true ∧ candidate.presented = [] ∧
    candidate.outcome = .noCommit (spec.consumedCause metadata).toNoCommit ∧
    candidate.next.machine.generation = (if candidate.ops.isEmpty then old.machine.generation else old.machine.generation+1) ∧
    candidate.next.machine.phase = (if candidate.ops.isEmpty then old.machine.phase else .awaitAck (old.machine.generation+1)) :=
  noCommit_conservation spec old records exactRecords consistent idle seq
    (spec.consumedCause metadata).toNoCommit (some metadata) true candidate done

/-- Refusal is exact through every verdict and retains the original source reason. -/
def sourceReject : FixedRefusal.SourceFailure → Reject Ref CE IE
  | .transport reason => .transport reason
  | .resource reason => .resource reason
  | .replyTooLarge => .capacity 0 0

theorem source_refusal (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (failure : FixedRefusal.SourceFailure) (verdict : EncodeVerdict) :
    deliver spec prior (.rejected (sourceReject failure)) verdict = .rejected prior (sourceReject failure) ∧
    FixedRefusal.recover (FixedRefusal.translate failure) = some failure :=
  ⟨rfl, FixedRefusal.source_roundtrip failure⟩

/-- An occurrence selected anywhere in an arbitrary actual trace has actual step semantics. -/
theorem occurrence_actual (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec)
    (position : Nat) (calls : List Invocation) (occurrence : Occurrence spec)
    (member : occurrence ∈ (runCalls spec initial position calls).2) :
    step spec occurrence.prior occurrence.invocation.request occurrence.invocation.verdict = occurrence.delivery := by
  induction calls generalizing initial position with
  | nil => simp [runCalls] at member
  | cons call rest ih =>
    simp only [runCalls, List.mem_cons] at member
    rcases member with same | later
    · subst occurrence; rfl
    · exact ih _ _ later

/-- Noninstalled calls anywhere in the unfiltered trace conserve state and commands. -/
theorem occurrence_stutter (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec)
    (position : Nat) (calls : List Invocation) (occurrence : Occurrence spec)
    (member : occurrence ∈ (runCalls spec initial position calls).2)
    (notInstalled : ∀ candidate, occurrence.delivery ≠ .installed candidate) :
    occurrence.delivery.state = occurrence.prior ∧ occurrence.delivery.commands = [] ∧
      occurrence.delivery.inputConsumed = false :=
  actual_noninstalled_stutter spec occurrence.prior occurrence.invocation occurrence.delivery
    (occurrence_actual spec initial position calls occurrence member) notInstalled
/-- Transport/resource source refusals at any trace position retain state,
    consumption, commands and the exact recoverable wire reason. -/
theorem occurrence_source_refusal (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec)
    (position : Nat) (calls : List Invocation) (occurrence : Occurrence spec)
    (member : occurrence ∈ (runCalls spec initial position calls).2)
    (failure : FixedRefusal.SourceFailure) (returned : State spec)
    (rejected : occurrence.delivery = .rejected returned (sourceReject failure)) :
    returned = occurrence.prior ∧ occurrence.delivery.commands = [] ∧
    occurrence.delivery.inputConsumed = false ∧
    FixedRefusal.recover (FixedRefusal.translate failure) = some failure := by
  have actual := occurrence_actual spec initial position calls occurrence member
  rw [rejected] at actual
  exact ⟨step_rejected_prior spec occurrence.prior returned occurrence.invocation.request
    occurrence.invocation.verdict (sourceReject failure) actual,
    by rw [rejected]; rfl, by rw [rejected]; rfl, FixedRefusal.source_roundtrip failure⟩

/-- Exact state, outcome, frame operations and command-ID correspondence at every
    installed occurrence, even after arbitrary refusals and recovery calls. -/
theorem occurrence_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec)
    (position : Nat) (calls : List Invocation) (occurrence : Occurrence spec)
    (member : occurrence ∈ (runCalls spec initial position calls).2)
    (candidate : Session2.Prepared spec) (installed : occurrence.delivery = .installed candidate) :
    occurrence.invocation.verdict = .ok ∧ Mirrors spec occurrence.prior occurrence.invocation.request candidate := by
  have actual := occurrence_actual spec initial position calls occurrence member
  rw [installed] at actual
  exact step_installed_mirror spec occurrence.prior occurrence.invocation.request occurrence.invocation.verdict candidate actual

theorem stageCommit_machine_step (s : Machine.State D C P)
    (hIdle : s.phase = .idle) (domain : D) (replica : P)
    (ops : List Host.Op) (commands : List C) :
    Machine.step s ⟨⟨s.epoch, s.nextTransportSeq, true⟩,
      .preparedCommit (.ok (domain, replica, ops, commands))⟩ =
      Machine.stageCommit s domain replica ops commands := by
  simp [Machine.step, Machine.prepare, Machine.preparePayload,
    Machine.deliver, hIdle]

theorem stageNoCommit_machine_step (s : Machine.State D C P)
    (hIdle : s.phase = .idle) (cause : NoCommitCause) (replica : P)
    (ops : List Host.Op) :
    Machine.step s ⟨⟨s.epoch, s.nextTransportSeq, true⟩,
      .preparedNoCommit cause replica ops⟩ =
      Machine.stageNoCommit s cause replica ops := by
  simp [Machine.step, Machine.prepare, Machine.preparePayload,
    Machine.deliver, hIdle]

theorem stageAck_machine_step (s : Machine.State D C P)
    (held : Held C) (hHeld : s.held = some held)
    (hCommit : held.commitId = s.commitId)
    (hPhase : s.phase = .awaitAck s.generation ∨
      s.phase = .awaitRemountAck s.generation) :
    Machine.step s ⟨⟨s.epoch, s.nextTransportSeq, true⟩,
      .ack s.generation s.commitId⟩ = Machine.stageAck s held := by
  rcases hPhase with hPhase | hPhase
  · simp [Machine.step, Machine.prepare, Machine.preparePayload,
      Machine.deliver, hPhase, hHeld, hCommit]
  · simp [Machine.step, Machine.prepare, Machine.preparePayload,
      Machine.deliver, hPhase, hHeld, hCommit]

theorem stageAckEmpty_machine_step (s : Machine.State D C P)
    (hHeld : s.held = none)
    (hPhase : s.phase = .awaitRemountAck s.generation) :
    Machine.step s ⟨⟨s.epoch, s.nextTransportSeq, true⟩,
      .ack s.generation s.commitId⟩ = Machine.stageAckEmpty s := by
  simp [Machine.step, Machine.prepare, Machine.preparePayload,
    Machine.deliver, hPhase, hHeld]

theorem stageRecovery_machine_step (s : Machine.State D C P)
    (replica : P) (ops : List Host.Op) (hPhase : s.phase = .idle) :
    Machine.step s ⟨⟨s.epoch, s.nextTransportSeq, true⟩,
      .preparedRecovery .hostInvariant s.generation (.ok (replica, ops))⟩ =
      Machine.stageRemount s replica ops := by
  simp [Machine.step, Machine.prepare, Machine.preparePayload,
    Machine.deliver, hPhase]

theorem stageFailureRemount_machine_step (s : Machine.State D C P)
    (replica : P) (ops : List Host.Op)
    (hPhase : s.phase = .awaitAck s.generation) :
    Machine.step s ⟨⟨s.epoch, s.nextTransportSeq, true⟩,
      .presentationFailed s.generation (.ok (replica, ops))⟩ =
      Machine.stageRemount s replica ops := by
  simp [Machine.step, Machine.prepare, Machine.preparePayload,
    Machine.deliver, hPhase]

theorem stageFailureRetire_machine_step (s : Machine.State D C P)
    (hPhase : s.phase = .awaitRemountAck s.generation) :
    Machine.step s ⟨⟨s.epoch, s.nextTransportSeq, true⟩,
      .presentationFailed s.generation (.error .allocationExhausted)⟩ =
      Machine.stageRetire s := by
  simp [Machine.step, Machine.prepare, Machine.preparePayload,
    Machine.deliver, hPhase]


end Lakeport.Web.Guarantees.LegacyTrace
