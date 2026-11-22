import LakeportWeb.Session2.AppPublic
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec

theorem decodeNamed_success_epoch (s : Schema) (limits : Limits) (id : Nat) (bytes : Bytes)
    (message : AppAdapter.Message) (success : decodeNamed s limits id bytes = .ok message) :
    ∃ payload, decodePayload limits bytes = .ok payload ∧
      payload.moduleEpoch = s.moduleEpoch.value ∧ message = .named id payload.code payload.term := by
  unfold decodeNamed at success
  cases decoded : decodePayload limits bytes with
  | error error => simp [decoded,Except.mapError,Except.bind] at success
  | ok payload =>
      simp only [decoded,Except.mapError,Except.bind] at success
      change (if payload.moduleEpoch ≠ s.moduleEpoch.value then Except.error InboundError.wrongModuleEpoch
        else Except.ok (AppAdapter.Message.named id payload.code payload.term)) = .ok message at success
      split at success
      · contradiction
      · rename_i same
        exact ⟨payload,rfl,by simpa using same,(Except.ok.inj success).symm⟩

theorem decodeNamed_wrong_epoch (s : Schema) (limits : Limits) (id : Nat) (bytes : Bytes)
    (payload : DataCodec.Payload) (decoded : decodePayload limits bytes = .ok payload)
    (wrong : payload.moduleEpoch ≠ s.moduleEpoch.value) :
    decodeNamed s limits id bytes = .error .wrongModuleEpoch := by
  simp [decodeNamed,decoded,Except.mapError,Except.bind,wrong]

theorem named_step_module_epoch (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode))
    (request : Request) (verdict : EncodeVerdict) (id : Nat) (bytes : Bytes)
    (named : request.payload = .named id bytes)
    (candidate : Prepared (specification s plan companion mounted descriptor profile fuel mode))
    (installed : step _ (.ready old) request verdict = .installed candidate) :
    ∃ payload, decodePayload mounted.limits bytes = .ok payload ∧
      payload.moduleEpoch = s.moduleEpoch.value := by
  obtain ⟨_,message,decoded,_⟩ := named_step_admitted _ old request verdict id bytes named candidate installed
  obtain ⟨payload,decoded,epoch,_⟩ := decodeNamed_success_epoch s mounted.limits id bytes message decoded
  exact ⟨payload,decoded,epoch⟩

theorem named_step_wrong_module_epoch (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode))
    (request : Request) (id : Nat) (bytes : Bytes) (payload : DataCodec.Payload)
    (named : request.payload = .named id bytes)
    (epoch : request.epoch.toCore = old.machine.epoch)
    (sequence : request.transportSeq = old.machine.nextTransportSeq)
    (idle : old.machine.phase = .idle)
    (ready : (specification s plan companion mounted descriptor profile fuel mode).producer.readiness old.machine.domain = .acceptExternal)
    (decoded : decodePayload mounted.limits bytes = .ok payload)
    (wrong : payload.moduleEpoch ≠ s.moduleEpoch.value)
    (verdict : EncodeVerdict) (notPreflight : verdict ≠ .preflight) :
    step (specification s plan companion mounted descriptor profile fuel mode) (.ready old) request verdict =
      .rejected (.ready old) (.inbound .wrongModuleEpoch) := by
  have readyActual : (AppAdapter.interface s plan companion).readiness old.machine.domain = .acceptExternal := ready
  have failed := decodeNamed_wrong_epoch s mounted.limits id bytes payload decoded wrong
  have prep : prepare (specification s plan companion mounted descriptor profile fuel mode) (.ready old) request =
      .rejected (.inbound .wrongModuleEpoch) := by
    simp [prepare,named,epoch,sequence,idle,Payload.valid,prepareNamed,specification,readyActual,failed]
  cases verdict <;> simp_all [step,deliver]
end Lakeport.Web.Session2.App
