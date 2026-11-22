import LakeportSession.Supervisor.DriverRetryIssueDomains
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem request_copy_success_shape (s : Supervisor.State) (origin : OriginId)
    (success : (requestCopy s origin).error = none) :
    ∃ copy, (requestCopy s origin).state.copying = some copy ∧ .copyPayload copy ∈ (requestCopy s origin).directives ∧
      copy.token = managedMintToken s .copy ∧ copy.origin = origin ∧ (requestCopy s origin).state.nextNonce = s.nextNonce + 1 := by
  simp only [requestCopy] at success ⊢
  repeat' first
    | (solve | cases success)
    | (solve | simp_all [ok,reject,managedMintToken])
    | split at success
    | dsimp only at success

theorem copy_managed_issue_fields (s : State) (origin : OriginId) (copy : Copy)
    (success : (publish s (requestCopy s.core origin)).error = none)
    (pending : (publish s (requestCopy s.core origin)).state.core.copying = some copy) :
    copy.token = managedMintToken s.core .copy ∧ copy.origin = origin ∧
      .copyPayload copy ∈ (publish s (requestCopy s.core origin)).directives ∧
      (publish s (requestCopy s.core origin)).state.core.nextNonce = s.core.nextNonce + 1 := by
  let raw := requestCopy s.core origin
  have rawSuccess := finish_success_raw_error s.core raw 0 success
  obtain ⟨fresh,held,source,token,original,frontier⟩ := request_copy_success_shape s.core origin rawSuccess
  have admitted := finish_success_admitted s.core raw 0 success
  have projected : (publish s raw).state.core.copying = raw.state.copying := by
    rw [publish_core]
    simp only [finishCore,rawSuccess,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false,admitted]
    rfl
  have same : fresh = copy := Option.some.inj (held.symm.trans (projected.symm.trans pending))
  cases same
  exact ⟨token,original,publish_success_copy_output s raw 0 copy success source,
    (publish_success_frontier_frame s raw 0 success).trans frontier⟩
end LakeportSession.Supervisor.Driver
