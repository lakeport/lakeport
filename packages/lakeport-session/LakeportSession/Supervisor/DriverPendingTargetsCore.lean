import LakeportSession.Supervisor.DriverPublication
import LakeportSession.Supervisor.DriverTraces
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Logical pending-call targets remain outside authoritative isolation histories.
This does not assert physical instance termination or host isolation. -/
def PendingTargetsLive (s : Supervisor.State) : Prop :=
  ∀ flight, s.flight = some flight → barredInstance s flight.token.binding.instanceId = false

/-- Finite proof-only transition evidence: an admitted directive supplies target
admission, or an old token survives without new teardown naming its instance.
No action history, validation oracle or proof field is retained in State. -/
def PendingAuthorityPlan (s : Supervisor.State) (result : Supervisor.Result) : Prop :=
  ∀ flight, result.state.flight = some flight →
    (∃ directive, directive ∈ result.directives ∧ directive.admissionAuthority = some flight.token.binding) ∨
    (∃ previous, s.flight = some previous ∧ previous.token = flight.token ∧
      flight.token.binding.instanceId ∉ quarantineIds (result.directives ++ candidateRetirement s result.state) ∧
      flight.token.binding.instanceId ∉ retirementIds (result.directives ++ candidateRetirement s result.state))

theorem pending_plan_empty (s : Supervisor.State) (result : Supervisor.Result)
    (empty : result.state.flight = none) : PendingAuthorityPlan s result := by
  intro flight stored
  rw [empty] at stored
  cases stored

theorem retirement_same_reload (s next : Supervisor.State) (same : next.reload = s.reload) :
    candidateRetirement s next = [] := by
  cases retained : s.reload <;> simp only [candidateRetirement,retained,same,Option.isNone_some,Bool.false_and,Bool.false_eq_true,ite_false]

theorem pending_plan_frame (s : Supervisor.State) (result : Supervisor.Result)
    (pending : result.state.flight = s.flight)
    (quarantines : quarantineIds (result.directives ++ candidateRetirement s result.state) = [])
    (retirements : retirementIds (result.directives ++ candidateRetirement s result.state) = []) : PendingAuthorityPlan s result := by
  intro flight stored
  refine Or.inr ⟨flight,pending.symm.trans stored,rfl,?_,?_⟩
  · rw [quarantines]; exact List.not_mem_nil
  · rw [retirements]; exact List.not_mem_nil

theorem pending_plan_issued (s : Supervisor.State) (result : Supervisor.Result) (flight : Flight)
    (pending : result.state.flight = some flight) (directive : Directive) (emitted : directive ∈ result.directives)
    (authority : directive.admissionAuthority = some flight.token.binding) : PendingAuthorityPlan s result := by
  intro actual stored
  rw [pending] at stored
  cases stored
  exact Or.inl ⟨directive,emitted,authority⟩

theorem recorded_histories_live (old proposed : Supervisor.State) (directives : List Directive) (target : Nat)
    (before : barredInstance old target = false) (notQuarantined : target ∉ quarantineIds directives)
    (notRetired : target ∉ retirementIds directives) : barredInstance (recordTargetHistories old proposed directives) target = false := by
  have absent : target ∉ old.quarantined ∧ target ∉ old.retiredInstances := by
    simpa only [barredInstance,List.contains_eq_mem,decide_eq_false_iff_not,Bool.or_eq_false_iff] using before
  simp only [barredInstance,recordTargetHistories,List.contains_eq_mem,decide_eq_false_iff_not,Bool.or_eq_false_iff]
  constructor
  · intro member
    rcases List.mem_append.mp member with previous | fresh
    · exact absent.1 previous
    · exact notQuarantined fresh
  · intro member
    rcases List.mem_append.mp member with previous | fresh
    · exact absent.2 previous
    · exact notRetired fresh

theorem finish_pending_targets_live (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (old : PendingTargetsLive s) (plan : PendingAuthorityPlan s result) :
    PendingTargetsLive (finishCore s result nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact old
  · by_cases allowed : targetsAllowed (withRetirements s result).state (withRetirements s result).directives = true
    · have selected : admitProposal s result = withRetirements s result := by unfold admitProposal; exact ite_eq_left allowed
      rw [selected]
      intro flight stored
      change result.state.flight = some flight at stored
      rcases plan flight stored with issued | retained
      · obtain ⟨directive,member,authority⟩ := issued
        have fullMember : directive ∈ (withRetirements s result).directives := List.mem_append_left _ member
        have single := List.all_eq_true.mp allowed directive fullMember
        have absent := TargetPolicy.allowed_authority (withRetirements s result).state directive flight.token.binding authority single
        simpa only [barredInstance,List.contains_eq_mem,decide_eq_false_iff_not,Bool.or_eq_false_iff] using absent
      · obtain ⟨previous,pending,same,notQuarantined,notRetired⟩ := retained
        have before := old previous pending
        rw [same] at before
        exact recorded_histories_live s result.state _ _ before notQuarantined notRetired
    · have selected : admitProposal s result = withRetirements s (targetAdmissionFault s (withRetirements s result).directives) := by
        unfold admitProposal
        exact ite_eq_right allowed
      rw [selected]
      intro flight stored
      change (fault s).state.flight = some flight at stored
      have empty : (fault s).state.flight = none := by unfold fault; dsimp only; split <;> rfl
      rw [empty] at stored
      cases stored

theorem publish_pending_targets_live (s : State) (result : Supervisor.Result) (nonce : Nat)
    (old : PendingTargetsLive s.core) (plan : PendingAuthorityPlan s.core result) :
    PendingTargetsLive (publish s result nonce).state.core := by
  rw [publish_core]
  exact finish_pending_targets_live s.core result nonce old plan
end LakeportSession.Supervisor.Driver
