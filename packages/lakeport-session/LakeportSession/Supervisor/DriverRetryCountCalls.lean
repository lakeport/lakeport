import LakeportSession.Supervisor.DriverRetryCounts
import LakeportSession.Supervisor.DriverProfileFlow
import LakeportSession.Supervisor.DriverRetryCountSelection
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem count_ack_update (s : State) (r : AckRetry) (leg : RemountLeg) (old : RetryCounts s)
    (bound : 0 < r.attemptsIssued ∧ r.attemptsIssued ≤ s.profile.maxAckAttempts) :
    RetryCounts {s with retries := {s.retries with ack := some r},remountLeg := leg} := by
  constructor
  · intro other present
    have equal : r = other := Option.some.inj present
    rw [←equal]
    exact bound
  · exact old.drain
  · exact old.delivery
  · exact old.copy

theorem start_ack_counts (s : State) (pub : Publication) (remount : Option Token)
    (old : RetryCounts s) (healthy : ProfileHealthy s) : RetryCounts (startAck s pub remount).state := by
  have published := publish_counts s (ackCore s.core pub) 0 old
  have profile := publish_profile_binding s (ackCore s.core pub) 0 (stable_ack s.core pub).1
  have positive := (profile_attempts_positive s healthy).1
  have firstBound : 0 < 1 ∧ 1 ≤ (publish s (ackCore s.core pub)).state.profile.maxAckAttempts := by
    rw [profile]
    omega
  simp only [startAck]
  repeat' first
    | exact old
    | exact published
    | (solve | apply count_ack_update; exact published; exact firstBound)
    | split
    | dsimp only

theorem retry_ack_counts (s : State) (old : RetryCounts s) : RetryCounts (retryAck s).state := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored]; exact old
  | some previous =>
    have published := publish_counts s (ackCore s.core previous.publication) 0 old
    have profile := publish_profile_binding s (ackCore s.core previous.publication) 0 (stable_ack s.core previous.publication).1
    have lower := (old.ack previous stored).1
    simp only [retryAck,stored]
    repeat' first
      | exact old
      | exact published
      | (solve | apply count_ack_update; exact published; rw [profile]; constructor <;> simp_all <;> omega)
      | split
      | dsimp only



theorem count_drain_update (s : State) (r : DrainRetry) (budget : Nat) (old : RetryCounts s)
    (bound : 0 < r.attemptsIssued ∧ r.attemptsIssued ≤ s.profile.maxDrainAttempts) :
    RetryCounts {s with retries := {s.retries with drain := some r},drainsLeft := budget} := by
  constructor
  · exact old.ack
  · intro other present
    have equal : r = other := Option.some.inj present
    rw [←equal]
    exact bound
  · exact old.delivery
  · exact old.copy

theorem count_delivery_update (s : State) (r : OriginRetry) (old : RetryCounts s)
    (bound : 0 < r.attemptsIssued ∧ r.attemptsIssued ≤ s.profile.maxDeliveryAttempts) :
    RetryCounts {s with retries := {s.retries with delivery := some r}} := by
  constructor
  · exact old.ack
  · exact old.drain
  · intro other present
    have equal : r = other := Option.some.inj present
    rw [←equal]
    exact bound
  · exact old.copy

theorem count_copy_update (s : State) (r : OriginRetry) (old : RetryCounts s)
    (bound : 0 < r.attemptsIssued ∧ r.attemptsIssued ≤ s.profile.maxCopyAttempts) :
    RetryCounts {s with retries := {s.retries with copy := some r}} := by
  constructor
  · exact old.ack
  · exact old.drain
  · exact old.delivery
  · intro other present
    have equal : r = other := Option.some.inj present
    rw [←equal]
    exact bound

theorem drain_counts (s : State) (old : RetryCounts s) (healthy : ProfileHealthy s) :
    RetryCounts (startDrain s).state := by
  have published := publish_counts s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 old
  have profile := publish_profile_binding s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 (stable_drain s.core s.core.binding s.profile.observerGrant).1
  simp only [startDrain]
  repeat' first
    | exact old
    | exact published
    | (solve | refine count_drain_update _ _ _ published ?_; rw [profile]; apply drain_selected_count s _ old healthy; assumption)
    | split
    | dsimp only

theorem delivery_counts (s : State) (id : OriginId) (old : RetryCounts s) (healthy : ProfileHealthy s) :
    RetryCounts (startDelivery s id).state := by
  have published := publish_counts s (deliveryCore s.core id) 0 old
  have profile := publish_profile_binding s (deliveryCore s.core id) 0 (stable_delivery s.core id).1
  simp only [startDelivery]
  repeat' first
    | exact old
    | exact published
    | (solve | refine count_delivery_update _ _ published ?_; rw [profile]; apply delivery_selected_count s id _ old healthy; assumption)
    | split
    | dsimp only

theorem copy_counts (s : State) (id : OriginId) (old : RetryCounts s) (healthy : ProfileHealthy s) :
    RetryCounts (startCopy s id).state := by
  have published := publish_counts s (requestCopy s.core id) 0 old
  have profile := publish_profile_binding s (requestCopy s.core id) 0 (stable_copy_request s.core id).1
  simp only [startCopy]
  repeat' first
    | exact old
    | exact published
    | (solve | refine count_copy_update _ _ published ?_; rw [profile]; apply copy_selected_count s id _ old healthy; assumption)
    | split
    | dsimp only

end LakeportSession.Supervisor.Driver
