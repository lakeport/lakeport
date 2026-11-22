import LakeportWeb.Session2.StepPreparation
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem named_step_admitted (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (verdict : EncodeVerdict) (id : Nat) (bytes : Bytes)
    (payload : request.payload = .named id bytes) (candidate : Prepared spec)
    (installed : step spec (.ready old) request verdict = .installed candidate) :
    spec.producer.readiness old.machine.domain = .acceptExternal ∧
    ∃ message, spec.decodeNamed id bytes = .ok message ∧ ∃ idle : old.machine.phase = .idle,
      prepareInput spec old old.machine.replica.replica.textRecords old.machine.replica.replica.textExact
        old.machine.replica.consistent idle request.transportSeq (.message message) = .prepared candidate := by
  have done := step_installed_preparation spec (.ready old) request verdict candidate installed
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
            cases readiness : spec.producer.readiness old.machine.domain with
            | drainObserver => simp [prepareNamed,readiness] at done
            | halted => simp [prepareNamed,readiness] at done
            | acceptExternal =>
                simp only [prepareNamed,readiness] at done
                cases decoded : spec.decodeNamed id bytes with
                | error error => simp [decoded] at done
                | ok message =>
                    simp only [decoded] at done
                    exact ⟨rfl,message,rfl,idle,done⟩
          · contradiction

theorem drain_step_admitted (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (verdict : EncodeVerdict) (payload : request.payload = .drain) (candidate : Prepared spec)
    (installed : step spec (.ready old) request verdict = .installed candidate) :
    spec.producer.readiness old.machine.domain = .drainObserver ∧ ∃ idle : old.machine.phase = .idle,
      prepareDecision spec old old.machine.replica.replica.textRecords old.machine.replica.replica.textExact
        old.machine.replica.consistent idle request.transportSeq .drain
        (spec.producer.drain old.machine.domain spec.fuel) = .prepared candidate := by
  have done := step_installed_preparation spec (.ready old) request verdict candidate installed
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
            cases readiness : spec.producer.readiness old.machine.domain with
            | acceptExternal => simp [prepareDrain,readiness] at done
            | halted => simp [prepareDrain,readiness] at done
            | drainObserver =>
                simp only [prepareDrain,readiness] at done
                exact ⟨rfl,idle,done⟩
          · contradiction
end Lakeport.Web.Session2
