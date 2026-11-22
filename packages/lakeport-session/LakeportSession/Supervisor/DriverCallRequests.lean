import LakeportSession.Supervisor.DriverCallSources
import LakeportSession.Supervisor.DriverDeliveryRequests
import LakeportSession.Supervisor.DriverDomainCallQueries
import LakeportSession.Supervisor.DriverRemountCallRequests
import LakeportSession.Supervisor.DriverRebuildRequests
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation

theorem receive_call_request (s : State) (message : External) (token : Token)
    (healthy : ProfileHealthy s)
    (emitted : .call token ∈ (receive s message).directives) :
    ∃ request, peekRequest (receive s message).state token = some request ∧ request.token = token := by
  cases message
  case input binding bytes => exact ⟨_,receive_input_call_request s binding bytes token emitted,rfl⟩
  case presentationFailed pub => exact ⟨_,receive_remount_call_request s pub token emitted,rfl⟩
  case hostAck pub => exact ⟨_,host_ack_call_request s pub token emitted,rfl⟩
  case remounted remount =>
    obtain ⟨pub,query⟩ := remounted_ack_call_request s remount token emitted
    exact ⟨_,query,rfl⟩
  case offer candidate profile => exact ⟨_,receive_load_call_request s candidate profile token healthy emitted,rfl⟩
  case checkpoint oldToken checkpoint =>
    obtain ⟨reload,stored,bound,query⟩ := receive_checkpoint_call_request s oldToken checkpoint token healthy emitted
    exact ⟨_,query,rfl⟩
  all_goals
    apply False.elim
    refine receive_call_absent_other s _ ?_ token emitted
    simp only [ExternalCallSite,not_false_eq_true]

theorem internal_call_request (s : State) (intent : Internal) (token : Token)
    (healthy : ProfileHealthy s) (authority : GrantAuthority s.core) (lifecycle : Lifecycle s.core.broker)
    (emitted : .call token ∈ (executeInternal s intent).directives) :
    ∃ request, peekRequest (executeInternal s intent).state token = some request ∧ request.token = token := by
  cases intent
  case ack =>
    obtain ⟨pub,query⟩ := internal_ack_call_request s token emitted
    exact ⟨_,query,rfl⟩
  case drain => exact ⟨_,internal_drain_call_request s token emitted,rfl⟩
  case delivery origin =>
    obtain ⟨owner,payload,stored,completed,query⟩ := delivery_call_request s origin token authority lifecycle emitted
    exact ⟨_,query,rfl⟩
  case cut id =>
    obtain ⟨reload,stored,candidate,query⟩ := internal_export_call_request s id token healthy emitted
    exact ⟨_,query,rfl⟩
  all_goals
    apply False.elim
    refine internal_call_absent_other s _ ?_ token emitted
    simp only [InternalCallSite,not_false_eq_true]

theorem event_call_request (s : State) (event : Event) (token : Token)
    (healthy : ProfileHealthy s) (authority : GrantAuthority s.core) (lifecycle : Lifecycle s.core.broker)
    (emitted : .call token ∈ (eventStep s event).directives) :
    ∃ request, peekRequest (eventStep s event).state token = some request ∧ request.token = token := by
  cases event with
  | external message => exact receive_call_request s message token healthy emitted
  | internal intent => exact internal_call_request s intent token healthy authority lifecycle emitted

/-- Every actual emitted app call after a checked bootstrap has an exact closed
request description. Physical export/reseed/host execution remain port gates. -/
theorem boot_trace_call_request (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (event : Event) (token : Token)
    (emitted : .call token ∈ (eventStep (trace initial events) event).directives) :
    ∃ request, peekRequest (eventStep (trace initial events) event).state token = some request ∧ request.token = token :=
  event_call_request (trace initial events) event token
    (boot_trace_profile binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted)
    (boot_trace_grant_authority binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted)
    (boot_trace_lifecycle binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted) emitted
end LakeportSession.Supervisor.Driver
