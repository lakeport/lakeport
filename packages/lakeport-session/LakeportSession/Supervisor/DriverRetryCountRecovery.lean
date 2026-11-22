import LakeportSession.Supervisor.DriverRetryCountCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem counts_frame (s next : State) (old : RetryCounts s)
    (profile : next.profile = s.profile) (retries : next.retries = s.retries) : RetryCounts next := by
  constructor
  · simpa only [profile,retries] using old.ack
  · simpa only [profile,retries] using old.drain
  · simpa only [profile,retries] using old.delivery
  · simpa only [profile,retries] using old.copy

theorem adopt_same_binding_profile (s : State) (result : Supervisor.Result)
    (same : (adoptCore s result).core.binding = s.core.binding) :
    (adoptCore s result).profile = s.profile := by
  unfold adoptCore at same ⊢
  split
  · rfl
  · rename_i accepted
    simp only [ite_eq_right accepted] at same
    exact profile_after_same_binding s result.state same

theorem publish_same_binding_profile (s : State) (result : Supervisor.Result) (nonce : Nat)
    (same : (publish s result nonce).state.core.binding = s.core.binding) :
    (publish s result nonce).state.profile = s.profile := adopt_same_binding_profile s _ same

theorem counts_rejected_map (s next : State) (token : Token) (old : RetryCounts s) (base : RetryCounts next)
    (profile : next.profile = s.profile) :
    RetryCounts {next with retries := {next.retries with ack := s.retries.ack.map (fun r => if r.status == .flying && r.attempt == token then {r with status := afterRejection r.attemptsIssued s.profile.maxAckAttempts} else r), drain := s.retries.drain.map (fun r => if r.status == .flying && r.attempt == token then {r with status := afterRejection r.attemptsIssued s.profile.maxDrainAttempts} else r), delivery := s.retries.delivery.map (fun r => if r.status == .flying && r.attempt == token then {r with status := afterRejection r.attemptsIssued s.profile.maxDeliveryAttempts} else r)}} := by
  constructor
  · intro r present
    rcases Option.map_eq_some_iff.mp present with ⟨previous,found,equal⟩
    subst r
    have bound := old.ack previous found
    split <;> simpa only [profile] using bound
  · intro r present
    rcases Option.map_eq_some_iff.mp present with ⟨previous,found,equal⟩
    subst r
    have bound := old.drain previous found
    split <;> simpa only [profile] using bound
  · intro r present
    rcases Option.map_eq_some_iff.mp present with ⟨previous,found,equal⟩
    subst r
    have bound := old.delivery previous found
    split <;> simpa only [profile] using bound
  · exact base.copy

theorem rejected_counts (s : State) (token : Token) (old : RetryCounts s) : RetryCounts (rejectCall s token).state := by
  have published := publish_counts s (Supervisor.prepare s.core (.rejected token)) 0 old
  simp only [rejectCall]
  split
  · exact published
  · apply counts_rejected_map s _ token old published
    apply publish_same_binding_profile
    simp_all

theorem retry_counts_resume (s : State) (key : RetryKey) (old : RetryCounts s) : RetryCounts (resume s key).state := by
  unfold resume
  split
  · exact old
  · cases key <;> dsimp only <;> constructor
    all_goals intro r present
    all_goals first
      | exact old.ack r present
      | exact old.drain r present
      | exact old.delivery r present
      | exact old.copy r present
      | rcases Option.map_eq_some_iff.mp present with ⟨previous,found,equal⟩
        subst r
        first
        | exact old.ack previous found
        | exact old.drain previous found
        | exact old.delivery previous found
        | exact old.copy previous found

theorem copy_failure_counts (s : State) (token : Token) (old : RetryCounts s) : RetryCounts (failCopy s token).state := by
  have published := publish_counts s (Supervisor.prepare s.core (.copyFailed token)) 0 old
  have profile := publish_profile_binding s (Supervisor.prepare s.core (.copyFailed token)) 0 (stable_copy_failure s.core token).1
  simp only [failCopy]
  split
  · exact published
  · cases stored : s.retries.copy with
    | none => simp only [stored]; exact published
    | some previous =>
      simp only [stored]
      split
      · exact published
      · refine count_copy_update _ _ published ?_
        rw [profile]
        exact old.copy previous stored

theorem counts_accepted_filter (s : State) (token : Token) (old : RetryCounts s) :
    RetryCounts {s with retries := {s.retries with drain := s.retries.drain.filter (fun r => r.attempt != token), delivery := s.retries.delivery.filter (fun r => r.attempt != token)}} := by
  constructor
  · exact old.ack
  · intro r present
    exact old.drain r (Option.filter_eq_some_iff.mp present).1
  · intro r present
    exact old.delivery r (Option.filter_eq_some_iff.mp present).1
  · exact old.copy

theorem accepted_counts (s : State) (reply : Accepted) (old : RetryCounts s) : RetryCounts (acceptCall s reply).state := by
  have published := publish_counts s (acceptCore s.core reply) 0 old
  simp only [acceptCall]
  split
  · exact published
  · exact counts_accepted_filter _ _ published

theorem remount_failure_counts (s : State) (token : Token) (failure : RemountFailure)
    (old : RetryCounts s) : RetryCounts (firstRemountFailure s token failure).state := by
  have published := publish_counts s (fault s.core) 0 old
  simp only [firstRemountFailure]
  repeat' first
    | exact old
    | exact counts_frame _ _ old rfl rfl
    | exact counts_frame _ _ published rfl rfl
    | split
    | dsimp only

end LakeportSession.Supervisor.Driver
