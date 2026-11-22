import LakeportSession.Supervisor.DriverCopyCallLinks
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Retained-copy app authority remains outside authoritative isolation histories.
The actual bytes source is the supervisor journal, not the app instance.
This does not assert physical instance termination or host isolation. -/
def CopyTargetsLive (s : Supervisor.State) : Prop :=
  ∀ copy, s.copying = some copy → barredInstance s copy.token.binding.instanceId = false

/-- Finite proof-only transition evidence: an admitted directive supplies target
admission, or an old token survives without new teardown naming its instance.
No action history, validation oracle or proof field is retained in State. -/
def CopyAuthorityPlan (s : Supervisor.State) (result : Supervisor.Result) : Prop :=
  ∀ copy, result.state.copying = some copy →
    (∃ directive, directive ∈ result.directives ∧ directive.admissionAuthority = some copy.token.binding) ∨
    (∃ previous, s.copying = some previous ∧ previous.token = copy.token ∧
      copy.token.binding.instanceId ∉ quarantineIds (result.directives ++ candidateRetirement s result.state) ∧
      copy.token.binding.instanceId ∉ retirementIds (result.directives ++ candidateRetirement s result.state))

theorem copy_authority_plan_empty (s : Supervisor.State) (result : Supervisor.Result)
    (empty : result.state.copying = none) : CopyAuthorityPlan s result := by
  intro copy stored
  rw [empty] at stored
  cases stored

theorem copy_authority_plan_frame (s : Supervisor.State) (result : Supervisor.Result)
    (pending : result.state.copying = s.copying)
    (quarantines : quarantineIds (result.directives ++ candidateRetirement s result.state) = [])
    (retirements : retirementIds (result.directives ++ candidateRetirement s result.state) = []) : CopyAuthorityPlan s result := by
  intro copy stored
  refine Or.inr ⟨copy,pending.symm.trans stored,rfl,?_,?_⟩
  · rw [quarantines]; exact List.not_mem_nil
  · rw [retirements]; exact List.not_mem_nil

theorem copy_authority_plan_issued (s : Supervisor.State) (result : Supervisor.Result) (copy : Copy)
    (pending : result.state.copying = some copy) (directive : Directive) (emitted : directive ∈ result.directives)
    (authority : directive.admissionAuthority = some copy.token.binding) : CopyAuthorityPlan s result := by
  intro actual stored
  rw [pending] at stored
  cases stored
  exact Or.inl ⟨directive,emitted,authority⟩

theorem finish_copy_targets_live (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (old : CopyTargetsLive s) (plan : CopyAuthorityPlan s result) :
    CopyTargetsLive (finishCore s result nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact old
  · by_cases allowed : targetsAllowed (withRetirements s result).state (withRetirements s result).directives = true
    · have selected : admitProposal s result = withRetirements s result := by unfold admitProposal; exact ite_eq_left allowed
      rw [selected]
      intro copy stored
      change result.state.copying = some copy at stored
      rcases plan copy stored with issued | retained
      · obtain ⟨directive,member,authority⟩ := issued
        have fullMember : directive ∈ (withRetirements s result).directives := List.mem_append_left _ member
        have single := List.all_eq_true.mp allowed directive fullMember
        have absent := TargetPolicy.allowed_authority (withRetirements s result).state directive copy.token.binding authority single
        simpa only [barredInstance,List.contains_eq_mem,decide_eq_false_iff_not,Bool.or_eq_false_iff] using absent
      · obtain ⟨previous,pending,same,notQuarantined,notRetired⟩ := retained
        have before := old previous pending
        rw [same] at before
        exact recorded_histories_live s result.state _ _ before notQuarantined notRetired
    · have selected : admitProposal s result = withRetirements s (targetAdmissionFault s (withRetirements s result).directives) := by
        unfold admitProposal
        exact ite_eq_right allowed
      rw [selected]
      intro copy stored
      change (fault s).state.copying = some copy at stored
      have empty : (fault s).state.copying = none := by unfold fault; dsimp only; split <;> rfl
      rw [empty] at stored
      cases stored

theorem publish_copy_targets_live (s : State) (result : Supervisor.Result) (nonce : Nat)
    (old : CopyTargetsLive s.core) (plan : CopyAuthorityPlan s.core result) :
    CopyTargetsLive (publish s result nonce).state.core := by
  rw [publish_core]
  exact finish_copy_targets_live s.core result nonce old plan
end LakeportSession.Supervisor.Driver
