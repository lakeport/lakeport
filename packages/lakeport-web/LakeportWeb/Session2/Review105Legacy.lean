import LakeportWeb.Session2.Legacy
import LakeportWeb.Session2.CauseLaws
import LakeportWeb.Session2.PublicAdmission
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem denied_conversion : Spec.ConsumedCause.denied.toNoCommit = .denied := rfl
theorem noHandler_conversion : Spec.ConsumedCause.noHandler.toNoCommit = .noHandler := rfl

namespace Legacy

theorem consumedCause_denied : consumedCause .denied = .denied := rfl
theorem consumedCause_noHandler : consumedCause .noHandler = .noHandler := rfl

/-- Exact outcome conversion for the two original legacy noncommit decisions.
    This is not a statement of state equivalence or route-codec correctness. -/
theorem legacy_noncommit_outcome (consumer : Reference.Consumer D E F C X)
    (image : Host.Protocol.CommandId → C → Except CE Bytes) (decoder : Nat → Bytes → Except IE X)
    (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification consumer image decoder descriptor profile fuel mode))
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (original : Reference.Decision D E F C consumer.view consumer.domainInv)
    (cause : NoCommitCause)
    (originalNoncommit : (original = .denied ∧ cause = .denied) ∨
      (original = .noHandler ∧ cause = .noHandler))
    (candidate : Prepared (specification consumer image decoder descriptor profile fuel mode))
    (done : prepareDecision _ old old.machine.replica.replica.textRecords
      old.machine.replica.replica.textExact old.machine.replica.consistent idle seq kind
      (decision consumer old.machine.domain original) = .prepared candidate) :
    candidate.outcome = .noCommit cause := by
  rcases originalNoncommit with ⟨rfl,rfl⟩ | ⟨rfl,rfl⟩
  · exact consumed_cause_image _ old _ _ _ idle seq kind .denied candidate done
  · exact consumed_cause_image _ old _ _ _ idle seq kind .noHandler candidate done

theorem named_legacy_noncommit_outcome (consumer : Reference.Consumer D E F C X)
    (image : Host.Protocol.CommandId → C → Except CE Bytes) (decoder : Nat → Bytes → Except IE X)
    (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification consumer image decoder descriptor profile fuel mode))
    (request : Request) (verdict : EncodeVerdict) (id : Nat) (bytes : Bytes) (message : X)
    (named : request.payload = .named id bytes) (decoded : decoder id bytes = .ok message)
    (cause : NoCommitCause)
    (original : (consumer.onExternal old.machine.domain.value old.machine.domain.invariant message = .denied ∧ cause = .denied) ∨
      (consumer.onExternal old.machine.domain.value old.machine.domain.invariant message = .noHandler ∧ cause = .noHandler))
    (candidate : Prepared (specification consumer image decoder descriptor profile fuel mode))
    (installed : step _ (.ready old) request verdict = .installed candidate) :
    candidate.outcome = .noCommit cause := by
  obtain ⟨ready,msg,decodeMsg,idle,done⟩ := named_step_admitted _ old request verdict id bytes named candidate installed
  have same : msg = message := Except.ok.inj (decodeMsg.symm.trans decoded)
  subst msg
  rw [prepareInput,ready] at done
  exact legacy_noncommit_outcome consumer image decoder descriptor profile fuel mode old idle
    request.transportSeq .input _ cause original candidate done
end Legacy
end Lakeport.Web.Session2
