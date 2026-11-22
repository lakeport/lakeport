import LakeportSession.Supervisor.DriverDrainIntent
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Existing completion records survive every actual journal action, including
rejections. This is journal data, not completion-delivery authority. -/
theorem completions_grow_step (broker : Broker) (action : Action) :
    broker.completions ⊆ (LakeportSession.step broker action).state.completions := by
  cases action <;> simp only [LakeportSession.step,enroll,releaseRecorded,commitBegin,withdraw,
    markUnknown,complete,deliveredAppCommit]
  all_goals repeat' first
    | (solve | exact fun _ member => member)
    | (solve | exact fun _ member => List.mem_append_left _ member)
    | split
    | dsimp only

theorem completions_grow_run (broker : Broker) (actions : List Action) :
    broker.completions ⊆ (LakeportSession.run broker actions).completions := by
  induction actions generalizing broker with
  | nil => exact fun _ member => member
  | cons action rest ih => exact fun entry member => ih _ (completions_grow_step broker action member)

theorem event_completions_grow (s : State) (event : Event) :
    s.core.broker.completions ⊆ (eventStep s event).state.core.broker.completions := by
  rw [event_broker_embedding]
  exact completions_grow_run s.core.broker _

theorem completion_presence_grows (before after : Broker) (origin : OriginId)
    (growth : before.completions ⊆ after.completions)
    (present : (completionFor before origin).isSome = true) :
    (completionFor after origin).isSome = true := by
  cases prior : completionFor before origin with
  | none => simp only [prior,Option.isSome_none,Bool.false_eq_true] at present
  | some payload =>
    have member := Reservation.completion_some_member before origin payload prior
    obtain ⟨entry,held,same⟩ := List.mem_map.mp member
    have retained : origin ∈ Reservation.completionIds after := List.mem_map.mpr ⟨entry,growth held,same⟩
    cases found : completionFor after origin with
    | none => exact False.elim (Reservation.completion_none_absent after origin found retained)
    | some result => rfl

/-- A local view transport lemma; actual pending-delivery preservation must
separately derive the owner, orphan and delivered-channel frames. -/
theorem delivery_live_completion_growth (before after : Supervisor.State) (origin : OriginId)
    (owners : after.owned = before.owned) (orphans : after.dispositions = before.dispositions)
    (delivered : after.broker.deliveries = before.broker.deliveries)
    (growth : before.broker.completions ⊆ after.broker.completions)
    (live : deliveryLive before origin = true) : deliveryLive after origin = true := by
  simp only [deliveryLive,Bool.and_eq_true] at live ⊢
  exact ⟨⟨⟨by rw [owners]; exact live.1.1.1,
    completion_presence_grows before.broker after.broker origin growth live.1.1.2⟩,
    by rw [orphans]; exact live.1.2⟩,by rw [delivered]; exact live.2⟩
end LakeportSession.Supervisor.Driver
