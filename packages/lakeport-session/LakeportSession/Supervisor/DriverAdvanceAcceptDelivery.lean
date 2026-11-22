import LakeportSession.Supervisor.DriverCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! All-state `acceptCall` delivery-record lemma (M26 Phase B target): after an
admitted accepted reply, no retained delivery record carries the replied token. -/

theorem accept_call_drops_replied_delivery (s : State) (reply : Accepted) (r : OriginRetry)
    (admitted : (publish s (acceptCore s.core reply)).error.isSome = false)
    (kept : (acceptCall s reply).state.retries.delivery = some r) : r.attempt ≠ reply.token := by
  unfold acceptCall at kept
  simp only [admitted,Bool.false_eq_true,ite_false] at kept
  have differs := (Option.filter_eq_some_iff.mp kept).2
  simpa using differs

end LakeportSession.Supervisor.Driver
