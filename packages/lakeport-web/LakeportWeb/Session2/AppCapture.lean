import LakeportWeb.Session2.AppRoutes
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

/-- Transient source evidence: current mounted admission produced this route. -/
def CaptureOrigin (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (request : Request)
    (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat) (text : String) (origin : Origin)
    (routed : Routed E F) : Prop :=
  ∃ nodeId admitted,
    resolveSerial old.machine.replica.replica.mounted serial = some nodeId ∧
    admitCapture old.machine.replica.replica.mounted old.machine.epoch old.machine.phase
      old.machine.replica.replica.lastValueWriteGen old.machine.generation old.machine.replica.replica.textRecords
      ⟨request.epoch.toCore,request.transportSeq,capturedGen,nodeId,kind,compSeq,text,origin⟩ = .ok admitted ∧
    admitted.route = some routed

def CaptureObservation (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (candidate : Prepared spec) : Prop :=
  candidate.app = none ∧ candidate.outcome = .noCommit .observationOnly ∧ candidate.inputConsumed = false ∧
    candidate.next.machine.domain = old.machine.domain ∧ candidate.next.machine.commitId = old.machine.commitId

namespace App
open Lakeport.App Producer
variable {s : Schema} {plan : RuntimePlan s}

theorem prepareElementCapture_full_report (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode)) (request : Request)
    (serial capturedGen : Nat) (event : ViewApi.ElementEvent)
    (idle : old.machine.phase = .idle)
    (candidate : Prepared (specification s plan companion mounted descriptor profile fuel mode))
    (done : prepareElementCapture (specification s plan companion mounted descriptor profile fuel mode)
      old request serial capturedGen event idle = .prepared candidate) :
    ∃ nodeId delivery,
      resolveSerial old.machine.replica.replica.mounted serial = some nodeId ∧
      Host.Element.admit old.machine.replica.replica.mounted old.machine.epoch old.machine.generation
        old.machine.phase ⟨request.epoch.toCore,capturedGen,nodeId,event⟩ = .ok delivery ∧
      installedReport _ candidate = outcomeReport old.machine.domain
        (Producer.prepare s plan companion old.machine.domain
          (AppAdapter.inputRequest (.event delivery.handler delivery.event)) fuel) := by
  obtain ⟨nodeId,delivery,resolved,admitted,inputDone⟩ := prepareElementCapture_source _ old request
    serial capturedGen event idle candidate done
  refine ⟨nodeId,delivery,resolved,admitted,?_⟩
  cases readiness : (specification s plan companion mounted descriptor profile fuel mode).producer.readiness old.machine.domain with
  | acceptExternal =>
      exact input_full_report s plan companion mounted descriptor profile fuel mode old
        old.machine.replica.replica.textRecords old.machine.replica.replica.textExact
        old.machine.replica.consistent idle request.transportSeq _ readiness candidate inputDone
  | drainObserver => simp [prepareInput,readiness] at inputDone
  | halted => simp [prepareInput,readiness] at inputDone

theorem elementCapture_step_full_report (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode)) (request : Request)
    (serial capturedGen : Nat) (event : ViewApi.ElementEvent)
    (verdict : EncodeVerdict) (payload : request.payload = .elementCapture serial capturedGen event)
    (candidate : Prepared (specification s plan companion mounted descriptor profile fuel mode))
    (installed : step (specification s plan companion mounted descriptor profile fuel mode) (.ready old)
      request verdict = .installed candidate) :
    ∃ nodeId delivery,
      resolveSerial old.machine.replica.replica.mounted serial = some nodeId ∧
      Host.Element.admit old.machine.replica.replica.mounted old.machine.epoch old.machine.generation
        old.machine.phase ⟨request.epoch.toCore,capturedGen,nodeId,event⟩ = .ok delivery ∧
      installedReport _ candidate = outcomeReport old.machine.domain
        (Producer.prepare s plan companion old.machine.domain
          (AppAdapter.inputRequest (.event delivery.handler delivery.event)) fuel) := by
  have done := step_installed_preparation _ (.ready old) request verdict candidate installed
  dsimp only [prepare] at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · split at done
      · contradiction
      · split at done
        · contradiction
        · simp only [payload] at done
          split at done
          · rename_i idle
            exact prepareElementCapture_full_report s plan companion mounted descriptor profile fuel mode
              old request serial capturedGen event idle candidate done
          · contradiction

theorem prepareCapture_full_report (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode)) (request : Request)
    (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat) (text : String) (origin : Origin)
    (idle : old.machine.phase = .idle)
    (candidate : Prepared (specification s plan companion mounted descriptor profile fuel mode))
    (done : prepareCapture (specification s plan companion mounted descriptor profile fuel mode)
      old request serial capturedGen kind compSeq text origin idle = .prepared candidate) :
    CaptureObservation _ old candidate ∨ ∃ routed,
      CaptureOrigin _ old request serial capturedGen kind compSeq text origin routed ∧
      installedReport _ candidate = outcomeReport old.machine.domain
        (Producer.prepare s plan companion old.machine.domain (AppAdapter.inputRequest (routedInput routed)) fuel) := by
  unfold prepareCapture at done
  split at done
  · split at done
    · split at done
      · contradiction
      · split at done
        · contradiction
        · split at done
          · contradiction
          · have image := noCommit_image _ old old.machine.replica.replica.textRecords
              old.machine.replica.replica.textExact old.machine.replica.consistent idle request.transportSeq
              .observationOnly none false candidate done
            exact Or.inl ⟨image.2.1,noCommit_outcome _ old old.machine.replica.replica.textRecords
              old.machine.replica.replica.textExact old.machine.replica.consistent idle request.transportSeq
              .observationOnly none false candidate done,image.2.2.1,image.1,image.2.2.2⟩
    · contradiction
  · rename_i nodeId resolved
    try dsimp only at done
    split at done
    · contradiction
    · rename_i admitted admittedDone
      let envelope : Protocol.Envelope :=
        ⟨request.epoch.toCore,request.transportSeq,capturedGen,nodeId,kind,compSeq,text,origin⟩
      let preserved := admitCapture_preserves_text old.machine.replica.replica.mounted
        old.machine.epoch old.machine.phase old.machine.replica.replica.lastValueWriteGen
        old.machine.generation old.machine.replica.replica.textRecords envelope admitted
        old.machine.replica.replica.textExact old.machine.replica.consistent admittedDone
      try dsimp only at done
      split at done
      · have image := noCommit_image _ old admitted.records preserved.1 preserved.2 idle request.transportSeq
          .observationOnly none false candidate done
        exact Or.inl ⟨image.2.1,noCommit_outcome _ old admitted.records preserved.1 preserved.2 idle request.transportSeq
          .observationOnly none false candidate done,image.2.2.1,image.1,image.2.2.2⟩
      · rename_i routed routeExact
        cases readiness : (specification s plan companion mounted descriptor profile fuel mode).producer.readiness old.machine.domain with
        | acceptExternal =>
            exact Or.inr ⟨routed,⟨nodeId,admitted,resolved,admittedDone,routeExact⟩,
              input_full_report s plan companion mounted descriptor profile fuel mode old admitted.records
                preserved.1 preserved.2 idle request.transportSeq (routedInput routed) readiness candidate done⟩
        | drainObserver => simp [prepareInput,readiness] at done
        | halted => simp [prepareInput,readiness] at done

theorem capture_step_full_report (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode))
    (request : Request) (verdict : EncodeVerdict)
    (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat) (text : String) (origin : Origin)
    (payload : request.payload = .capture serial capturedGen kind compSeq text origin)
    (candidate : Prepared (specification s plan companion mounted descriptor profile fuel mode))
    (installed : step (specification s plan companion mounted descriptor profile fuel mode) (.ready old) request verdict = .installed candidate) :
    CaptureObservation _ old candidate ∨ ∃ routed,
      CaptureOrigin _ old request serial capturedGen kind compSeq text origin routed ∧
      installedReport _ candidate = outcomeReport old.machine.domain
        (Producer.prepare s plan companion old.machine.domain (AppAdapter.inputRequest (routedInput routed)) fuel) := by
  have done := step_installed_preparation _ (.ready old) request verdict candidate installed
  dsimp only [prepare] at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · split at done
      · contradiction
      · split at done
        · contradiction
        · simp only [payload] at done
          split at done
          · rename_i idle
            exact prepareCapture_full_report s plan companion mounted descriptor profile fuel mode old request
              serial capturedGen kind compSeq text origin idle candidate done
          · contradiction
end App
end Lakeport.Web.Session2
