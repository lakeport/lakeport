import LakeportWeb.Session2.StepPreparation
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals

theorem pending_step_sequence (spec : Spec D Msg Meta Ref CE IE E F C) (pending : Pending spec)
    (request : Request) (verdict : EncodeVerdict) (candidate : Prepared spec)
    (installed : step spec (.pending pending) request verdict = .installed candidate) :
    request.transportSeq = 0 ∧ candidate.next.machine.nextTransportSeq = 1 ∧
      candidate.inputConsumed = false ∧ candidate.app = none := by
  have done := step_installed_preparation spec (.pending pending) request verdict candidate installed
  dsimp only [prepare,preparePending] at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · rename_i sequence
      have zero : request.transportSeq = 0 := by simpa using sequence
      split at done
      · contradiction
      · cases payload : request.payload <;> simp only [payload] at done
        case «initialize» =>
          split at done
          · unfold rendererFailure at done
            split at done <;> contradiction
          · cases done
            exact ⟨zero,rfl,rfl,rfl⟩
        all_goals contradiction
end Lakeport.Web.Session2
