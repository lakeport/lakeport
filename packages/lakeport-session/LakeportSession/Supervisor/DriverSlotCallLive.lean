import LakeportSession.Supervisor.DriverSlotLive
import LakeportSession.Supervisor.DriverSlotCallFrames
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem slots_ack_update (s : State) (r : AckRetry) (leg : RemountLeg)
    (old : SlotLive s) (awaiting : s.core.awaiting = some r.publication) :
    SlotLive {s with retries := {s.retries with ack := some r},remountLeg := leg} := by
  constructor
  · intro other present
    have equal : r = other := Option.some.inj present
    rw [←equal]
    exact awaiting
  · exact old.delivery
  · exact old.copy

theorem no_error_of_not_some (result : Result) (absent : result.error.isSome ≠ true) : result.error = none := by
  cases equal : result.error with
  | none => rfl
  | some error => rw [equal] at absent; exact False.elim (absent rfl)

theorem start_ack_slots_live (s : State) (pub : Publication) (remount : Option Token)
    (old : SlotLive s) : SlotLive (startAck s pub remount).state := by
  have published := publish_slots_live s (ackCore s.core pub) 0 old
  simp only [startAck]
  repeat' first
    | exact old
    | exact published
    | (solve | apply slots_ack_update; exact published; apply publish_ack_awaiting; apply no_error_of_not_some; assumption)
    | split
    | dsimp only

theorem retry_ack_slots_live (s : State) (old : SlotLive s) : SlotLive (retryAck s).state := by
  cases equal : s.retries.ack with
  | none => simp only [retryAck,equal]; exact old
  | some previous =>
    have published := publish_slots_live s (ackCore s.core previous.publication) 0 old
    simp only [retryAck,equal]
    repeat' first
      | exact old
      | exact published
      | (solve | apply slots_ack_update; exact published; apply publish_ack_awaiting; apply no_error_of_not_some; assumption)
      | split
      | dsimp only

theorem slots_drain_update (s : State) (retry : DrainRetry) (budget : Nat) (old : SlotLive s) :
    SlotLive {s with retries := {s.retries with drain := some retry},drainsLeft := budget} :=
  ⟨old.ack,old.delivery,old.copy⟩

theorem drain_slots_live (s : State) (old : SlotLive s) : SlotLive (startDrain s).state := by
  have published := publish_slots_live s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 old
  simp only [startDrain]
  repeat' first
    | exact old
    | exact published
    | exact slots_drain_update _ _ _ published
    | split
    | dsimp only

theorem slots_accepted_filter (s : State) (token : Token) (old : SlotLive s) :
    SlotLive {s with retries := {s.retries with drain := s.retries.drain.filter (fun r => r.attempt != token), delivery := s.retries.delivery.filter (fun r => r.attempt != token)}} := by
  constructor
  · exact old.ack
  · intro r present
    exact old.delivery r (Option.filter_eq_some_iff.mp present).1
  · exact old.copy

theorem accepted_slots_live (s : State) (reply : Accepted) (old : SlotLive s) :
    SlotLive (acceptCall s reply).state := by
  have published := publish_slots_live s (acceptCore s.core reply) 0 old
  simp only [acceptCall]
  split
  · exact published
  · exact slots_accepted_filter _ _ published

theorem slots_delivery_update (s : State) (r : OriginRetry) (old : SlotLive s)
    (live : deliveryLive s.core r.origin = true) :
    SlotLive {s with retries := {s.retries with delivery := some r}} := by
  constructor
  · exact old.ack
  · intro other present
    have equal : r = other := Option.some.inj present
    rw [←equal]
    exact live
  · exact old.copy

theorem delivery_slots_live (s : State) (id : OriginId) (old : SlotLive s) :
    SlotLive (startDelivery s id).state := by
  have published := publish_slots_live s (deliveryCore s.core id) 0 old
  simp only [startDelivery]
  repeat' first
    | exact old
    | exact published
    | (solve | apply slots_delivery_update; exact published; apply publish_delivery_live; apply no_error_of_not_some; assumption)
    | split
    | dsimp only

theorem slots_copy_update (s : State) (r : OriginRetry) (old : SlotLive s)
    (live : eligible s.core.broker r.origin = true) :
    SlotLive {s with retries := {s.retries with copy := some r}} := by
  constructor
  · exact old.ack
  · exact old.delivery
  · intro other present
    have equal : r = other := Option.some.inj present
    rw [←equal]
    exact live

theorem copy_slots_live (s : State) (id : OriginId) (old : SlotLive s) :
    SlotLive (startCopy s id).state := by
  have published := publish_slots_live s (requestCopy s.core id) 0 old
  simp only [startCopy]
  repeat' first
    | exact old
    | exact published
    | (solve | apply slots_copy_update; exact published; apply publish_copy_live; apply no_error_of_not_some; assumption)
    | split
    | dsimp only

theorem slots_leg_update (s : State) (leg : RemountLeg) (old : SlotLive s) :
    SlotLive {s with remountLeg := leg} := ⟨old.ack,old.delivery,old.copy⟩

theorem remount_failure_slots_live (s : State) (token : Token) (failure : RemountFailure)
    (old : SlotLive s) : SlotLive (firstRemountFailure s token failure).state := by
  have published := publish_slots_live s (fault s.core) 0 old
  simp only [firstRemountFailure]
  repeat' first
    | exact old
    | exact slots_leg_update _ _ old
    | exact slots_leg_update _ _ published
    | split
    | dsimp only

theorem resume_slots_live (s : State) (key : RetryKey) (old : SlotLive s) :
    SlotLive (resume s key).state := by
  unfold resume
  split
  · exact old
  · cases key <;> dsimp only <;> constructor
    all_goals intro r present
    all_goals first
      | exact old.ack r present
      | exact old.delivery r present
      | exact old.copy r present
      | rcases Option.map_eq_some_iff.mp present with ⟨previous,found,equal⟩
        subst r
        first
        | exact old.ack previous found
        | exact old.delivery previous found
        | exact old.copy previous found

end LakeportSession.Supervisor.Driver
