import LakeportSession.Supervisor.DriverProfileInvariant
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Issued-attempt counts, independently bounded for all four retained slots.
This does not assert readiness, physical execution or historical ack lineage. -/
structure RetryCounts (s : State) : Prop where
  ack : ∀ r, s.retries.ack = some r → 0 < r.attemptsIssued ∧ r.attemptsIssued ≤ s.profile.maxAckAttempts
  drain : ∀ r, s.retries.drain = some r → 0 < r.attemptsIssued ∧ r.attemptsIssued ≤ s.profile.maxDrainAttempts
  delivery : ∀ r, s.retries.delivery = some r → 0 < r.attemptsIssued ∧ r.attemptsIssued ≤ s.profile.maxDeliveryAttempts
  copy : ∀ r, s.retries.copy = some r → 0 < r.attemptsIssued ∧ r.attemptsIssued ≤ s.profile.maxCopyAttempts

theorem counts_empty (s : State) (empty : s.retries = {}) : RetryCounts s := by
  constructor <;> intro r present <;> rw [empty] at present <;> cases present

theorem counts_filtered (s : State) (next : Supervisor.State) (leg : RemountLeg)
    (budget : Nat) (snapshot : Option ProfileSnapshot) (old : RetryCounts s) :
    RetryCounts {s with core := next,remountLeg := leg,drainsLeft := budget,profileSnapshot := snapshot,retries := {s.retries with ack := s.retries.ack.filter (fun r => next.awaiting == some r.publication), delivery := s.retries.delivery.filter (fun r => deliveryLive next r.origin), copy := s.retries.copy.filter (fun r => eligible next.broker r.origin)}} := by
  constructor
  · intro r present
    exact old.ack r (Option.filter_eq_some_iff.mp present).1
  · exact old.drain
  · intro r present
    exact old.delivery r (Option.filter_eq_some_iff.mp present).1
  · intro r present
    exact old.copy r (Option.filter_eq_some_iff.mp present).1

theorem adopt_counts (s : State) (result : Supervisor.Result) (old : RetryCounts s) :
    RetryCounts (adoptCore s result) := by
  by_cases ordinary : (result.error.isSome && result.error != some .appContractFault) = true
  · simp only [adoptCore,ite_eq_left ordinary]
    exact old
  · simp only [adoptCore,ite_eq_right ordinary]
    by_cases changed : (result.state.binding != s.core.binding) = true
    · simp only [changed,Bool.true_or,ite_true]
      exact counts_empty _ rfl
    · have same : result.state.binding = s.core.binding := by simp_all
      have profile := profile_after_same_binding s result.state same
      simp only [profile,changed,Bool.false_or]
      repeat' first
        | exact counts_empty _ rfl
        | exact counts_filtered s _ _ _ _ old
        | split
        | dsimp only

theorem publish_counts (s : State) (proposal : Supervisor.Result) (nonce : Nat) (old : RetryCounts s) :
    RetryCounts (publish s proposal nonce).state := adopt_counts s _ old

theorem profile_attempts_positive (s : State) (healthy : ProfileHealthy s) :
    0 < s.profile.maxAckAttempts ∧ 0 < s.profile.maxDrainAttempts ∧
      0 < s.profile.maxDeliveryAttempts ∧ 0 < s.profile.maxCopyAttempts := by
  have admitted := healthy.current
  simp only [Profile.valid,Bool.and_eq_true,decide_eq_true_eq] at admitted
  exact ⟨admitted.1.1.1.2,admitted.1.1.2,admitted.1.2,admitted.2⟩

end LakeportSession.Supervisor.Driver
