import LakeportWeb.Session2.ActualFields
import LakeportWeb.Session2.Trace
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals

def StateGenesis (spec : Spec D Msg Meta Ref CE IE E F C) (origin : AppCommit) : State spec → Prop
  | .pending pending => spec.appCommit pending.genesis = origin
  | .ready old => old.genesisAppCommit = origin

theorem pending_step_genesis (spec : Spec D Msg Meta Ref CE IE E F C) (pending : Pending spec)
    (request : Request) (verdict : EncodeVerdict) (candidate : Prepared spec)
    (installed : step spec (.pending pending) request verdict = .installed candidate) :
    candidate.next.genesisAppCommit = spec.appCommit pending.genesis := by
  have done := step_installed_preparation spec (.pending pending) request verdict candidate installed
  dsimp only [prepare,preparePending] at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · split at done
      · contradiction
      · cases payload : request.payload <;> simp only [payload] at done
        case «initialize» =>
          split at done
          · unfold rendererFailure at done
            split at done <;> contradiction
          · cases done
            rfl
        all_goals contradiction

theorem step_genesis (spec : Spec D Msg Meta Ref CE IE E F C) (origin : AppCommit)
    (prior : State spec) (genesis : StateGenesis spec origin prior) (request : Request) (verdict : EncodeVerdict) :
    StateGenesis spec origin (step spec prior request verdict).state := by
  cases actual : step spec prior request verdict with
  | installed candidate =>
      cases prior with
      | pending pending => exact (pending_step_genesis spec pending request verdict candidate actual).trans genesis
      | ready old => exact (step_ready_genesis spec old request verdict candidate actual).trans genesis
  | preflight returned =>
      have same := step_preflight_prior spec prior returned request verdict actual
      subst returned
      exact genesis
  | rejected returned reason =>
      have same := step_rejected_prior spec prior returned request verdict reason actual
      subst returned
      exact genesis
  | internalFault returned fault =>
      have same := step_fault_prior spec prior returned request verdict fault actual
      subst returned
      exact genesis

theorem runCalls_genesis (spec : Spec D Msg Meta Ref CE IE E F C) (origin : AppCommit)
    (initial : State spec) (genesis : StateGenesis spec origin initial) (position : Nat) (calls : List Invocation) :
    StateGenesis spec origin (runCalls spec initial position calls).1 := by
  induction calls generalizing initial position with
  | nil => exact genesis
  | cons call rest ih =>
      apply ih (initial := (step spec initial call.request call.verdict).state) (position := position+1)
      exact step_genesis spec origin initial genesis call.request call.verdict
end Lakeport.Web.Session2
