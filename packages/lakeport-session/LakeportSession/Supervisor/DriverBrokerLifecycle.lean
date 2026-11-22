import LakeportSession.Supervisor.DriverSafety
import LakeportSession.Supervisor.DriverTraces
import LakeportSession.Supervisor.BrokerLifecycle
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem event_broker_embedding (s : State) (event : Event) :
    (eventStep s event).state.core.broker = LakeportSession.run s.core.broker (eventStep s event).actions := by
  cases event with
  | external message => exact (receive_safe s message).2
  | internal intent => exact (internal_safe s intent).2

theorem event_lifecycle (s : State) (event : Event) (old : Reservation.Lifecycle s.core.broker) :
    Reservation.Lifecycle (eventStep s event).state.core.broker := by
  rw [event_broker_embedding]
  exact Reservation.lifecycle_run _ _ old

theorem trace_lifecycle (s : State) (events : List Event) (old : Reservation.Lifecycle s.core.broker) :
    Reservation.Lifecycle (trace s events).core.broker := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_lifecycle s event old)

theorem boot_trace_lifecycle (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    Reservation.Lifecycle (trace initial events).core.broker := by
  apply trace_lifecycle
  unfold boot at booted
  split at booted
  · simp only [Except.ok.injEq] at booted
    subst initial
    exact Reservation.lifecycle_init budget
  · simp at booted

theorem completion_not_withdrawn (broker : Broker) (id : OriginId) (payload : Payload)
    (lifecycle : Reservation.Lifecycle broker) (completed : completionFor broker id = some payload) : id ∉ broker.withdrawn := by
  have member := Reservation.completion_some_member broker id payload completed
  have handed := lifecycle.completion_handed member
  have separate := (List.nodup_append.mp lifecycle.handed_withdrawn_nodup).2.2
  intro withdrawn
  exact separate id handed id withdrawn rfl

theorem completed_open (s : Supervisor.State) (id : OriginId) (payload : Payload)
    (lifecycle : Reservation.Lifecycle s.broker) (completed : completionFor s.broker id = some payload)
    (undelivered : (s.broker.deliveries.any fun d => d.origin == id) = false) : id ∈ openOrigins s := by
  have member := Reservation.completion_some_member s.broker id payload completed
  have table := Reservation.completion_table s.broker lifecycle member
  have notWithdrawn := completion_not_withdrawn s.broker id payload lifecycle completed
  have withdrawn : s.broker.withdrawn.contains id = false := by simpa using notWithdrawn
  apply List.mem_filter.mpr
  refine ⟨table,?_⟩
  simp only [withdrawn,undelivered,Bool.not_false,Bool.and_self]

end LakeportSession.Supervisor.Driver
