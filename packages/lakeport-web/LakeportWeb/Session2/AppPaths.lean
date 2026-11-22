import LakeportWeb.Session2.AppPublication
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer
variable {s : Schema} {plan : RuntimePlan s}

theorem named_step_attempt (spec : AppSpec s plan) (old : Ready spec)
    (request : Request) (verdict : EncodeVerdict) (id : Nat) (bytes : Bytes) (message : AppAdapter.Message)
    (payload : request.payload = .named id bytes)
    (ready : spec.producer.readiness old.machine.domain = .acceptExternal)
    (decoded : spec.decodeNamed id bytes = .ok message) (candidate : Prepared spec)
    (installed : step spec (.ready old) request verdict = .installed candidate) :
    ∃ idle : old.machine.phase = .idle,
      prepareDecision spec old old.machine.replica.replica.textRecords old.machine.replica.replica.textExact
        old.machine.replica.consistent idle request.transportSeq .input
        (spec.producer.prepare old.machine.domain (.message message) spec.fuel) = .prepared candidate := by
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
            simp only [prepareNamed,ready,decoded,prepareInput] at done
            exact ⟨idle,done⟩
          · contradiction

theorem drain_step_attempt (spec : AppSpec s plan) (old : Ready spec)
    (request : Request) (verdict : EncodeVerdict)
    (payload : request.payload = .drain)
    (ready : spec.producer.readiness old.machine.domain = .drainObserver) (candidate : Prepared spec)
    (installed : step spec (.ready old) request verdict = .installed candidate) :
    ∃ idle : old.machine.phase = .idle,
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
            simp only [prepareDrain,ready] at done
            exact ⟨idle,done⟩
          · contradiction
end Lakeport.Web.Session2.App
