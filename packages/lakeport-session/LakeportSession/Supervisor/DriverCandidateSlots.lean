import LakeportSession.Supervisor.DriverSlotLive
import LakeportSession.Supervisor.DriverCandidateAccepted
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem filter_retained {α : Type} (option : Option α) (predicate : α → Bool)
    (admitted : ∀ value, option = some value → predicate value = true) :
    option.filter predicate = option := by
  cases equal : option with
  | none => rfl
  | some value => exact Option.filter_some_pos (admitted value equal)

theorem candidate_filter_live (s : State) (live : SlotLive s) : candidateRetryFilter s = s.retries := by
  have ack := filter_retained s.retries.ack (fun r => s.core.awaiting == some r.publication)
    (fun r present => beq_iff_eq.mpr (live.ack r present))
  have delivery := filter_retained s.retries.delivery (fun r => deliveryLive s.core r.origin) live.delivery
  have copy := filter_retained s.retries.copy (fun r => eligible s.core.broker r.origin) live.copy
  simp only [candidateRetryFilter,ack,delivery,copy]

theorem accepted_candidate_slots (s : State) (reply : Accepted) (candidate : Candidate)
    (admitted : precandidatePending s.core reply.token = some candidate)
    (authority : barredInstance s.core s.core.binding.instanceId = false)
    (live : SlotLive s) : (acceptCall s reply).state.retries = s.retries := by
  rw [accepted_candidate_driver_frame s reply candidate admitted authority]
  exact candidate_filter_live s live

end LakeportSession.Supervisor.Driver
