import LakeportWeb.Session2.AppProgress
import LakeportWeb.Session2.PublicAdmission
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer
section
variable {s : Schema} {plan : RuntimePlan s} {companion : Companion s plan}
  {mounted : CommandBytes.Mounted s} {descriptor : Bytes} {profile : Profile} {fuel : Nat} {mode : Mode}
local notation "configured" => specification s plan companion mounted descriptor profile fuel mode

theorem public_named_consumed (old : Ready configured) (request : Request) (verdict : EncodeVerdict)
    (id : Nat) (bytes : Bytes) (payload : request.payload = .named id bytes) (candidate : Prepared configured)
    (installed : step configured (.ready old) request verdict = .installed candidate) : candidate.inputConsumed = true := by
  obtain ⟨ready,message,decoded,idle,attempt⟩ := named_step_admitted configured old request verdict id bytes payload candidate installed
  exact input_prepared_consumed old old.machine.replica.replica.textRecords old.machine.replica.replica.textExact
    old.machine.replica.consistent idle request.transportSeq (.message message) candidate attempt

theorem public_named_full_report (old : Ready configured) (request : Request) (verdict : EncodeVerdict)
    (id : Nat) (bytes : Bytes) (payload : request.payload = .named id bytes) (candidate : Prepared configured)
    (installed : step configured (.ready old) request verdict = .installed candidate) :
    ∃ message, (configured).decodeNamed id bytes = .ok message ∧
      installedReport configured candidate = outcomeReport old.machine.domain
        (Producer.prepare s plan companion old.machine.domain (AppAdapter.inputRequest (.message message)) fuel) := by
  obtain ⟨ready,message,decoded,idle,attempt⟩ := named_step_admitted configured old request verdict id bytes payload candidate installed
  exact ⟨message,decoded,named_step_full_report s plan companion mounted descriptor profile fuel mode old request verdict
    id bytes message payload ready decoded candidate installed⟩

theorem public_drain_unconsumed (old : Ready configured) (request : Request) (verdict : EncodeVerdict)
    (payload : request.payload = .drain) (candidate : Prepared configured)
    (installed : step configured (.ready old) request verdict = .installed candidate) : candidate.inputConsumed = false := by
  have ready := (drain_step_admitted configured old request verdict payload candidate installed).1
  exact drain_step_unconsumed old request verdict payload ready candidate installed

theorem public_drain_progress (old : Ready configured) (request : Request) (verdict : EncodeVerdict)
    (payload : request.payload = .drain) (candidate : Prepared configured)
    (installed : step configured (.ready old) request verdict = .installed candidate) :
    queueRank s candidate.next.machine.domain < queueRank s old.machine.domain := by
  have ready := (drain_step_admitted configured old request verdict payload candidate installed).1
  exact drain_step_progress old request verdict payload ready candidate installed

theorem public_drain_full_report (old : Ready configured) (request : Request) (verdict : EncodeVerdict)
    (payload : request.payload = .drain) (candidate : Prepared configured)
    (installed : step configured (.ready old) request verdict = .installed candidate) :
    installedReport configured candidate = outcomeReport old.machine.domain
      (Producer.prepare s plan companion old.machine.domain .drain fuel) := by
  have ready := (drain_step_admitted configured old request verdict payload candidate installed).1
  exact drain_step_full_report s plan companion mounted descriptor profile fuel mode old request verdict payload ready candidate installed
end
end Lakeport.Web.Session2.App
