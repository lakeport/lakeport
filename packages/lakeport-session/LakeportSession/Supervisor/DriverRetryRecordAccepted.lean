import LakeportSession.Supervisor.DriverRetryRecordCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem accept_managed_record (s : State) (reply : Accepted) (kind : ManagedRetryClass) :
    ManagedRecordInherited kind s (acceptCall s reply).state := by
  have safe := publish_managed_record s (acceptCore s.core reply) 0 kind
  cases kind with
  | observer =>
    simp only [acceptCall]
    split
    · exact safe
    · intro retry present
      apply safe retry
      exact managed_mapped_filter_record (publish s (acceptCore s.core reply)).state.retries.drain
        (fun original => original.attempt != reply.token) observerRetryRecord retry present
  | delivery =>
    simp only [acceptCall]
    split
    · exact safe
    · intro retry present
      apply safe retry
      exact managed_mapped_filter_record (publish s (acceptCore s.core reply)).state.retries.delivery
        (fun original => original.attempt != reply.token) originRetryRecord retry present
  | copy =>
    simp only [acceptCall]
    split <;> exact safe
end LakeportSession.Supervisor.Driver
