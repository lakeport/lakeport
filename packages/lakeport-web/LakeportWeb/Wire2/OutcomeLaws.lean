import LakeportWeb.Wire2.Model
import LakeportWeb.Session2.SimulationPublic
import LakeportWeb.Session2.StepPreparation
import LakeportWeb.Session2.AppLaws
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer Session2

private def ResultImage (value : Except Machine.Outcome (Machine.Result D C P)) : Prop :=
  match value with
  | .error rejected => rejected.rejected = true
  | .ok result => normalOutcome result.outcome result.state.commitId result.state.generation result.state.phase

private theorem machine_payload_image (s : Machine.State D C P) (payload : Machine.Payload D C P) :
    ResultImage (Machine.preparePayload s payload) := by
  cases payload <;> simp only [Machine.preparePayload,Machine.stageNoCommit]
  all_goals repeat first
    | split
    | simp_all [ResultImage,Machine.Outcome.rejected,Machine.stageCommit,Machine.stageNoCommit,
        Machine.stageAck,Machine.stageAckEmpty,Machine.stageRemount,Machine.stageRetire,normalOutcome]

private theorem machine_prepare_image (s : Machine.State D C P) (input : Machine.Input D C P) :
    ResultImage (Machine.prepare s input) := by
  unfold Machine.prepare
  split
  · rfl
  · split
    · rfl
    · split
      · rfl
      · exact machine_payload_image s input.payload

private theorem machine_step_image (s : Machine.State D C P) (input : Machine.Input D C P) :
    (Machine.step s input).outcome.rejected = true ∨
      normalOutcome (Machine.step s input).outcome (Machine.step s input).state.commitId
        (Machine.step s input).state.generation (Machine.step s input).state.phase := by
  have image := machine_prepare_image s input
  cases prepared : Machine.prepare s input with
  | error rejected => exact Or.inl (by simpa [Machine.step,prepared,Machine.reject,ResultImage] using image)
  | ok result =>
      simp only [prepared,ResultImage] at image
      by_cases fit : input.envelope.fits = true
      · exact Or.inr (by simpa [Machine.step,prepared,Machine.deliver,fit] using image)
      · have nofit : input.envelope.fits = false := by cases fitsEq : input.envelope.fits <;> simp_all
        exact Or.inl (by simp [Machine.step,prepared,Machine.deliver,nofit,Machine.reject,Machine.Outcome.rejected])


private theorem projected_ready_not_rejected (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (candidate : Session2.Prepared spec) (before input)
    (projected : projectedInput spec (.ready old) request candidate = some (before,input)) :
    candidate.outcome.rejected = false := by
  cases outcomeEq : candidate.outcome <;> simp_all [projectedInput,outcomeEq,Machine.Outcome.rejected]

private theorem pending_normal (spec : Spec D Msg Meta Ref CE IE E F C) (pending : Pending spec)
    (request : Request) :
    AllPrepared (fun candidate => normalOutcome candidate.outcome candidate.next.machine.commitId
      candidate.next.machine.generation candidate.next.machine.phase) (preparePending spec pending request) := by
  unfold preparePending
  split
  · trivial
  · split
    · trivial
    · split
      · trivial
      · cases payload : request.payload <;> simp only [payload]
        case «initialize» =>
          split
          · exact rendererFailure_allPrepared _ _
          · simp [AllPrepared,prepared,normalOutcome,mountReady,Machine.stageRemount,bootSeed]
        all_goals trivial

theorem prepare_outcome_image (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (candidate : Session2.Prepared spec)
    (prepared : Session2.prepare spec prior request = .prepared candidate) :
    normalOutcome candidate.outcome candidate.next.machine.commitId
      candidate.next.machine.generation candidate.next.machine.phase := by
  cases prior with
  | pending pending =>
    have image := pending_normal spec pending request
    change preparePending spec pending request = .prepared candidate at prepared
    simpa only [prepared,AllPrepared] using image
  | ready old =>
    have mirror : Mirrors spec (.ready old) request candidate := by
      simpa only [prepared,AllPrepared] using prepare_mirror spec (.ready old) request
    rcases mirror with ⟨before,input,projected,stateEq,outcomeEq,opsEq,idsEq⟩
    have live := projected_ready_not_rejected spec old request candidate before input projected
    have image := machine_step_image before input
    rw [stateEq,outcomeEq] at image
    rcases image with rejected | normal
    · rw [live] at rejected
      contradiction
    · exact normal

theorem installed_outcome_image (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (verdict : EncodeVerdict) (candidate : Session2.Prepared spec)
    (installed : Session2.step spec prior request verdict = .installed candidate) :
    normalOutcome candidate.outcome candidate.next.machine.commitId
      candidate.next.machine.generation candidate.next.machine.phase := by
  have prepared := Session2.step_installed_preparation spec prior request verdict candidate installed
  exact prepare_outcome_image spec prior request candidate prepared

private theorem pending_initial_fields (spec : Spec D Msg Meta Ref CE IE E F C) (pending : Pending spec)
    (request : Request) :
    AllPrepared (fun candidate => request.payload = .initialize ∧ candidate.outcome = .remounting 1 ∧
      candidate.inputConsumed = false ∧ candidate.app = none) (preparePending spec pending request) := by
  unfold preparePending
  split
  · trivial
  · split
    · trivial
    · split
      · trivial
      · cases payload : request.payload <;> simp only [payload]
        case «initialize» =>
          split
          · exact rendererFailure_allPrepared _ _
          · exact ⟨True.intro,rfl,rfl,rfl⟩
        all_goals trivial

theorem pending_installed_initialize (spec : Spec D Msg Meta Ref CE IE E F C) (pending : Pending spec)
    (request : Request) (verdict : EncodeVerdict) (candidate : Session2.Prepared spec)
    (installed : Session2.step spec (.pending pending) request verdict = .installed candidate) :
    request.payload = .initialize ∧ candidate.outcome = .remounting 1 ∧
      candidate.inputConsumed = false ∧ candidate.app = none := by
  have prepared := Session2.step_installed_preparation spec (.pending pending) request verdict candidate installed
  change preparePending spec pending request = .prepared candidate at prepared
  simpa only [prepared,AllPrepared] using pending_initial_fields spec pending request

theorem installed_initialize_pending (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (verdict : EncodeVerdict) (candidate : Session2.Prepared spec)
    (initializeRequest : request.payload = .initialize)
    (installed : Session2.step spec prior request verdict = .installed candidate) :
    ∃ pending, prior = .pending pending ∧ candidate.outcome = .remounting 1 ∧
      candidate.inputConsumed = false ∧ candidate.app = none := by
  cases prior with
  | pending pending =>
      have fields := pending_installed_initialize spec pending request verdict candidate installed
      exact ⟨pending,rfl,fields.2⟩
  | ready old =>
      have prepared := Session2.step_installed_preparation spec (.ready old) request verdict candidate installed
      simp only [Session2.prepare,initializeRequest] at prepared
      split at prepared
      · contradiction
      · split at prepared
        · contradiction
        · split at prepared
          · contradiction
          · simp [Payload.valid] at prepared

theorem appInfo_success_initialize (spec : Spec D Msg Meta Ref CE IE E F C) (request : Request)
    (info : Reply2.Structural.AppInfo) (done : appInfo spec request = .ok (some info)) :
    request.payload = .initialize ∧ info.mode = mode spec.mode ∧ info.descriptor = spec.descriptor := by
  unfold appInfo at done
  split at done
  · rename_i payload
    cases checked : narrow spec.descriptor.length with
    | error error => simp [checked,bind,Except.bind] at done
    | ok length =>
      simp only [checked,bind,Except.bind] at done
      change Except.ok (some (Reply2.Structural.AppInfo.mk (mode spec.mode) spec.descriptor)) = .ok (some info) at done
      cases done
      exact ⟨payload,rfl,rfl⟩
  · change Except.ok none = Except.ok (some info) at done
    simp at done

theorem appInfo_noninitialize (spec : Spec D Msg Meta Ref CE IE E F C) (request : Request)
    (noninitialize : request.payload ≠ .initialize) : appInfo spec request = .ok none := by
  cases payload : request.payload <;> simp_all [appInfo]

theorem mounted_appInfo_descriptor (s : App.Schema) (plan : App.RuntimePlan s)
    (companion : Producer.Companion s plan) (commandLimits descriptorLimits : DataCodec.Limits)
    (profile : Session2.Profile) (fuel : Nat) (selectedMode : Session2.Mode)
    (spec : Session2.App.AppSpec s plan)
    (mountedSpec : Session2.App.mount s plan companion commandLimits descriptorLimits profile fuel selectedMode = .ok spec)
    (request : Request) (info : Reply2.Structural.AppInfo) (projected : appInfo spec request = .ok (some info)) :
    ∃ mounted descriptor, Producer.CommandBytes.mount s commandLimits = .ok mounted ∧
      Producer.CommandBytes.encodeDescriptor descriptorLimits (Producer.CommandBytes.configurationOf s mounted.limits) = .ok descriptor ∧
      info.mode = mode selectedMode ∧ info.descriptor = descriptor := by
  obtain ⟨mounted,descriptor,mountDone,encoded,specEq⟩ :=
    Session2.App.mount_success s plan companion commandLimits descriptorLimits profile fuel selectedMode spec mountedSpec
  have fields := appInfo_success_initialize spec request info projected
  subst spec
  exact ⟨mounted,descriptor,mountDone,encoded,fields.2⟩
end Lakeport.Web.Wire2.Model
