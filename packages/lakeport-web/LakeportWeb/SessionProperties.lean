import LakeportWeb.Guarantees.SessionExecution
import LakeportWeb.Guarantees.LegacyTrace
namespace Lakeport.Web.SessionProperties
open Session2 Host Host.Protocol Host.Renderer
variable {D Msg Meta Ref CE IE E F C : Type}
variable (spec : Spec D Msg Meta Ref CE IE E F C)

/-- Current execution laws replace the old copied-rejection encoding. The exact
    original source statements remain in the independent migration inventory. -/
theorem step_exact_rejection (prior : State spec) (request : Request) (verdict : EncodeVerdict)
    (delivery : Delivery spec) (actual : step spec prior request verdict = delivery)
    (notInstalled : ∀ candidate, delivery ≠ .installed candidate) :
    delivery.state = prior ∧ delivery.commands = [] ∧ delivery.inputConsumed = false :=
  Guarantees.SessionExecution.failure_exact spec prior request verdict delivery actual notInstalled

theorem step_noCommit_domain_commit (old : Ready spec) (request : Request) (verdict : EncodeVerdict)
    (candidate : Session2.Prepared spec) (cause : NoCommitCause)
    (actual : step spec (.ready old) request verdict = .installed candidate)
    (outcome : candidate.outcome = .noCommit cause) :
    candidate.next.machine.domain = old.machine.domain ∧
    candidate.next.machine.commitId = old.machine.commitId ∧ candidate.presented = [] :=
  Guarantees.SessionExecution.noCommit_exact spec old request verdict candidate cause actual outcome

theorem step_watermark_mono (prior : State spec) (request : Request) (verdict : EncodeVerdict) :
    Guarantees.SessionExecution.released spec prior ≤
      Guarantees.SessionExecution.released spec (step spec prior request verdict).state :=
  Guarantees.SessionExecution.step_watermark spec prior request verdict

theorem runTrace_watermark (initial : State spec) (position : Nat) (calls : List Invocation) :
    Guarantees.SessionExecution.released spec initial ≤
      Guarantees.SessionExecution.released spec (runCalls spec initial position calls).1 :=
  Guarantees.SessionExecution.trace_watermark spec initial position calls

theorem runTrace_id_bounds (initial : State spec) (position : Nat) (calls : List Invocation)
    (id : CommandId) (member : id ∈ issuedIds (runCalls spec initial position calls).2) :
    Guarantees.SessionExecution.released spec initial < id.commitId ∧
      id.commitId ≤ Guarantees.SessionExecution.released spec (runCalls spec initial position calls).1 :=
  Guarantees.SessionExecution.trace_id_bounds spec initial position calls id member

theorem runTrace_commandIds_nodup (initial : State spec) (position : Nat) (calls : List Invocation) :
    (issuedIds (runCalls spec initial position calls).2).Nodup :=
  Guarantees.SessionExecution.trace_commands_once spec initial position calls

/-- An actual command-bearing call requires every original ACK gate, releases
    the actual held commit, clears ownership, and advances its watermark. -/
theorem runTrace_matching_ack (initial : State spec) (position : Nat) (calls : List Invocation)
    (occurrence : Occurrence spec) (member : occurrence ∈ (runCalls spec initial position calls).2)
    (nonempty : occurrence.delivery.commands ≠ []) :
    ∃ candidate, occurrence.delivery = .installed candidate ∧ ∃ old : Ready spec,
      occurrence.prior = .ready old ∧ ∃ generation cid held,
      occurrence.invocation.request.payload = .ack generation cid ∧
      AckGates old.machine occurrence.invocation.request generation cid ∧ old.machine.held = some held ∧
      held.commitId = cid ∧ cid = old.machine.commitId ∧ candidate.outcome = .presented cid ∧
      candidate.next.machine.held = none ∧ candidate.next.machine.phase = .idle ∧
      candidate.next.machine.releasedThrough = max old.machine.releasedThrough cid :=
  runCalls_commands_matching_ack_full spec initial position calls occurrence member nonempty
end Lakeport.Web.SessionProperties
