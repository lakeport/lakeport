import LakeportSession.Supervisor.DriverRetryCounts
import LakeportSession.Supervisor.DriverCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem drain_selected_count (s : State) (count : Nat) (old : RetryCounts s)
    (healthy : ProfileHealthy s)
    (selected : (match s.retries.drain with
      | none => some 1
      | some previous => if previous.status == .ready && previous.attemptsIssued < s.profile.maxDrainAttempts && keyLive s previous.key then some (previous.attemptsIssued + 1) else none) = some count) :
    0 < count ∧ count ≤ s.profile.maxDrainAttempts := by
  have positive := profile_attempts_positive s healthy
  cases stored : s.retries.drain with
  | none =>
    simp only [stored] at selected
    repeat' first
      | (solve | have equal := Option.some.inj selected; subst count; omega)
      | cases selected
      | split at selected
  | some previous =>
    have bound := old.drain previous stored
    simp only [stored] at selected
    split at selected
    · have equal := Option.some.inj selected
      subst count
      simp_all
      omega
    · cases selected

theorem delivery_selected_count (s : State) (id : OriginId) (count : Nat) (old : RetryCounts s)
    (healthy : ProfileHealthy s)
    (selected : (match s.retries.delivery with
      | none => if deliveryHead s.core == some id then some 1 else none
      | some previous => if previous.origin == id && previous.status == .ready && previous.attemptsIssued < s.profile.maxDeliveryAttempts && keyLive s previous.deliveryKey then some (previous.attemptsIssued + 1) else none) = some count) :
    0 < count ∧ count ≤ s.profile.maxDeliveryAttempts := by
  have positive := profile_attempts_positive s healthy
  cases stored : s.retries.delivery with
  | none =>
    simp only [stored] at selected
    repeat' first
      | (solve | have equal := Option.some.inj selected; subst count; omega)
      | cases selected
      | split at selected
  | some previous =>
    have bound := old.delivery previous stored
    simp only [stored] at selected
    split at selected
    · have equal := Option.some.inj selected
      subst count
      simp_all
      omega
    · cases selected

theorem copy_selected_count (s : State) (id : OriginId) (count : Nat) (old : RetryCounts s)
    (healthy : ProfileHealthy s)
    (selected : (match s.retries.copy with
      | none => some 1
      | some previous => if previous.origin == id && previous.status == .ready && previous.attemptsIssued < s.profile.maxCopyAttempts && keyLive s previous.copyKey then some (previous.attemptsIssued + 1) else none) = some count) :
    0 < count ∧ count ≤ s.profile.maxCopyAttempts := by
  have positive := profile_attempts_positive s healthy
  cases stored : s.retries.copy with
  | none =>
    simp only [stored] at selected
    repeat' first
      | (solve | have equal := Option.some.inj selected; subst count; omega)
      | cases selected
      | split at selected
  | some previous =>
    have bound := old.copy previous stored
    simp only [stored] at selected
    split at selected
    · have equal := Option.some.inj selected
      subst count
      simp_all
      omega
    · cases selected

end LakeportSession.Supervisor.Driver
