import LakeportWeb.Session2.AppConsumption
import LakeportWeb.Session2.AppCapture
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec
namespace App
open Lakeport.App Producer
variable {s : Schema} {plan : RuntimePlan s}

theorem prepareCapture_consumption (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode)) (request : Request)
    (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat) (text : String) (origin : Origin)
    (idle : old.machine.phase = .idle)
    (candidate : Prepared (specification s plan companion mounted descriptor profile fuel mode))
    (done : prepareCapture (specification s plan companion mounted descriptor profile fuel mode)
      old request serial capturedGen kind compSeq text origin idle = .prepared candidate) :
    CaptureObservation _ old candidate ∨ candidate.inputConsumed = true := by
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
        exact Or.inr (input_prepared_consumed old admitted.records preserved.1 preserved.2 idle
          request.transportSeq (routedInput routed) candidate done)

theorem capture_step_consumption (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode))
    (request : Request) (verdict : EncodeVerdict)
    (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat) (text : String) (origin : Origin)
    (payload : request.payload = .capture serial capturedGen kind compSeq text origin)
    (candidate : Prepared (specification s plan companion mounted descriptor profile fuel mode))
    (installed : step (specification s plan companion mounted descriptor profile fuel mode) (.ready old) request verdict = .installed candidate) :
    CaptureObservation _ old candidate ∨ candidate.inputConsumed = true := by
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
            exact prepareCapture_consumption s plan companion mounted descriptor profile fuel mode old request
              serial capturedGen kind compSeq text origin idle candidate done
          · contradiction
end App
end Lakeport.Web.Session2
