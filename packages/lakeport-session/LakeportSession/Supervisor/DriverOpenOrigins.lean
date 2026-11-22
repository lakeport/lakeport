import LakeportSession.Supervisor.DriverBrokerLifecycle
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Terminal journal records only accumulate. This does not require a port claim
and includes arbitrary rejected broker actions. -/
structure TerminalGrowth (before after : Broker) : Prop where
  withdrawn : before.withdrawn ⊆ after.withdrawn
  deliveries : before.deliveries ⊆ after.deliveries

theorem terminal_growth_refl (broker : Broker) : TerminalGrowth broker broker :=
  ⟨fun _ member => member,fun _ member => member⟩

theorem terminal_growth_trans (a b c : Broker) (first : TerminalGrowth a b) (second : TerminalGrowth b c) :
    TerminalGrowth a c := ⟨fun _ member => second.withdrawn (first.withdrawn member),
      fun _ member => second.deliveries (first.deliveries member)⟩

theorem terminal_growth_step (broker : Broker) (action : Action) :
    TerminalGrowth broker (LakeportSession.step broker action).state := by
  cases action <;> simp only [LakeportSession.step,enroll,releaseRecorded,commitBegin,withdraw,
    markUnknown,complete,deliveredAppCommit]
  all_goals repeat' first
    | (solve | exact terminal_growth_refl broker)
    | (solve | exact ⟨fun _ member => member,fun _ member => member⟩)
    | (solve | exact ⟨fun _ member => List.mem_append_left _ member,fun _ member => member⟩)
    | (solve | exact ⟨fun _ member => member,fun _ member => List.mem_append_left _ member⟩)
    | split
    | dsimp only

theorem terminal_growth_run (broker : Broker) (actions : List Action) :
    TerminalGrowth broker (LakeportSession.run broker actions) := by
  induction actions generalizing broker with
  | nil => exact terminal_growth_refl broker
  | cons action rest ih => exact terminal_growth_trans broker _ _ (terminal_growth_step broker action) (ih _)

theorem open_origin_backward (before after : Supervisor.State) (id : OriginId)
    (growth : TerminalGrowth before.broker after.broker)
    (registered : id ∈ before.broker.table.map Entry.origin) (opened : id ∈ openOrigins after) :
    id ∈ openOrigins before := by
  obtain ⟨_,eligible⟩ := List.mem_filter.mp opened
  simp only [Bool.and_eq_true,Bool.not_eq_true'] at eligible
  have withdrawn : before.broker.withdrawn.contains id = false := by
    cases found : before.broker.withdrawn.contains id with
    | false => rfl
    | true =>
      have member := growth.withdrawn (List.contains_iff_mem.mp found)
      have contrary := List.contains_iff_mem.mpr member
      rw [eligible.1] at contrary
      cases contrary
  have delivered : (before.broker.deliveries.any fun d => d.origin == id) = false := by
    cases found : (before.broker.deliveries.any fun d => d.origin == id) with
    | false => rfl
    | true =>
      obtain ⟨delivery,member,origin⟩ := List.any_eq_true.mp found
      have contrary : (after.broker.deliveries.any fun d => d.origin == id) = true := List.any_eq_true.mpr ⟨delivery,growth.deliveries member,origin⟩
      rw [eligible.2] at contrary
      cases contrary
  exact List.mem_filter.mpr ⟨registered,by simp only [withdrawn,delivered,Bool.not_false,Bool.and_self]⟩

theorem event_terminal_growth (s : State) (event : Event) :
    TerminalGrowth s.core.broker (eventStep s event).state.core.broker := by
  rw [event_broker_embedding]
  exact terminal_growth_run s.core.broker _
end LakeportSession.Supervisor.Driver
