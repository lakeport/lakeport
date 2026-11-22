import LakeportWeb.Session2.Step
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer

theorem prepare_named_inbound (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (old : Session2.Ready spec)
    (request : Session2.Request) (id : Nat) (bytes : DataCodec.Bytes) (error : IE)
    (payload : request.payload = .named id bytes) (idle : old.machine.phase = .idle)
    (epoch : request.epoch.toCore = old.machine.epoch) (sequence : request.transportSeq = old.machine.nextTransportSeq)
    (ready : spec.producer.readiness old.machine.domain = .acceptExternal)
    (decoded : spec.decodeNamed id bytes = .error error) :
    Session2.prepare spec (.ready old) request = .rejected (.inbound error) := by
  simp [Session2.prepare,payload,idle,epoch,sequence,Session2.Payload.valid,Session2.prepareNamed,ready,decoded]

theorem step_named_inbound (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (old : Session2.Ready spec)
    (request : Session2.Request) (verdict : Session2.EncodeVerdict) (id : Nat) (bytes : DataCodec.Bytes) (error : IE)
    (payload : request.payload = .named id bytes) (idle : old.machine.phase = .idle)
    (epoch : request.epoch.toCore = old.machine.epoch) (sequence : request.transportSeq = old.machine.nextTransportSeq)
    (ready : spec.producer.readiness old.machine.domain = .acceptExternal)
    (decoded : spec.decodeNamed id bytes = .error error) (nonpreflight : verdict ≠ .preflight) :
    Session2.step spec (.ready old) request verdict = .rejected (.ready old) (.inbound error) := by
  have prepared := prepare_named_inbound spec old request id bytes error payload idle epoch sequence ready decoded
  cases verdict <;> simp_all [Session2.step,Session2.deliver]

theorem step_named_stale_sequence (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (old : Session2.Ready spec)
    (request : Session2.Request) (verdict : Session2.EncodeVerdict)
    (live : (old.machine.phase == .retired) = false) (epoch : request.epoch.toCore = old.machine.epoch)
    (sequence : request.transportSeq ≠ old.machine.nextTransportSeq) (nonpreflight : verdict ≠ .preflight) :
    Session2.step spec (.ready old) request verdict = .rejected (.ready old) (.transport (.legacy .sequence)) := by
  have prepared : Session2.prepare spec (.ready old) request = .rejected (.transport (.legacy .sequence)) := by
    simp [Session2.prepare,live,epoch,sequence]
  cases verdict <;> simp_all [Session2.step,Session2.deliver]

theorem step_named_wrong_epoch (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (old : Session2.Ready spec)
    (request : Session2.Request) (verdict : Session2.EncodeVerdict)
    (live : (old.machine.phase == .retired) = false) (epoch : request.epoch.toCore ≠ old.machine.epoch)
    (nonpreflight : verdict ≠ .preflight) :
    Session2.step spec (.ready old) request verdict = .rejected (.ready old) (.transport (.legacy .epoch)) := by
  have prepared : Session2.prepare spec (.ready old) request = .rejected (.transport (.legacy .epoch)) := by
    simp [Session2.prepare,live,epoch]
  cases verdict <;> simp_all [Session2.step,Session2.deliver]

theorem step_retired_before_named (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (old : Session2.Ready spec)
    (request : Session2.Request) (verdict : Session2.EncodeVerdict) (retired : old.machine.phase = .retired)
    (nonpreflight : verdict ≠ .preflight) :
    Session2.step spec (.ready old) request verdict = .rejected (.ready old) (.transport .retired) := by
  have prepared : Session2.prepare spec (.ready old) request = .rejected (.transport .retired) := by simp [Session2.prepare,retired]
  cases verdict <;> simp_all [Session2.step,Session2.deliver]
end Lakeport.Web.Wire2.Model
