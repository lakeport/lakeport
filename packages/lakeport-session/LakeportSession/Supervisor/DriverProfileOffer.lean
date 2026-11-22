import LakeportSession.Supervisor.DriverProfileCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def offeredImage (s : Supervisor.State) (candidate : Candidate) : Supervisor.State :=
  {s with phase := .offered,usedCandidates := s.usedCandidates ++ [candidate.id],usedInstances := s.usedInstances ++ [candidate.instanceId],     reload := some ⟨candidate,none,none,[],s.binding,s.artifact,s.grants,none,none⟩,     flight := some ⟨⟨{s.binding with instanceId := candidate.instanceId},s.nextNonce,.load⟩,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩,     nextNonce := s.nextNonce + 1}
def offeredResult (s : Supervisor.State) (candidate : Candidate) : Supervisor.Result :=
  ok (offeredImage s candidate) [.call ⟨{s.binding with instanceId := candidate.instanceId},s.nextNonce,.load⟩]

theorem offer_core_cases (s : Supervisor.State) (candidate : Candidate) :
    (∃ error, error ≠ .appContractFault ∧ offerCore s candidate = reject s error) ∨
    (offerCore s candidate = offeredResult s candidate ∧ s.reload = none ∧
      barredInstance s candidate.instanceId = false ∧ candidate.instanceId ≠ s.binding.instanceId) := by
  simp only [offerCore]
  repeat' first
    | exact Or.inl ⟨.policyUnavailable,by decide,rfl⟩
    | exact Or.inl ⟨.denied,by decide,rfl⟩
    | exact Or.inl ⟨.busy,by decide,rfl⟩
    | split
  apply Or.inr
  refine ⟨rfl,?_,?_,?_⟩
  · cases hr : s.reload <;> simp_all
  · simp_all
  · simp_all

theorem finish_offer (s : Supervisor.State) (candidate : Candidate) :
    finishCore s (offerCore s candidate) = offerCore s candidate := by
  rcases offer_core_cases s candidate with rejected | accepted
  · obtain ⟨error,different,equal⟩ := rejected
    rw [equal]
    simp [finishCore,reject,different]
  · obtain ⟨equal,empty,live,fresh⟩ := accepted
    rw [equal]
    simp_all [finishCore,ok,offeredResult,offeredImage,admitProposal,withRetirements,candidateRetirement,
      recordTargetHistories,quarantineIds,retirementIds,Directive.targetClass,targetsAllowed,targetAllowed,
      ordinaryDirectives,journalDirectives,LakeportSession.run,barredInstance]

theorem offer_profile_state (s next : State) (candidate : Candidate) (profile : Profile) (healthy : ProfileHealthy s)
    (valid : profile.valid candidate.grants = true) (fresh : candidate.instanceId ≠ s.core.binding.instanceId)
    (binding : next.core.binding = s.core.binding) (grants : next.core.grants = s.core.grants)
    (reload : next.core.reload = some ⟨candidate,none,none,[],s.core.binding,s.core.artifact,s.core.grants,none,none⟩)
    (before : paused next.core = false) (current : next.profile = s.profile)
    (snapshot : next.profileSnapshot = some ⟨s.core.binding,candidate,s.profile,profile,none⟩)
    (budget : next.drainsLeft ≤ next.profile.maxDrainChain) : ProfileHealthy next := by
  constructor
  · simpa only [current,grants] using healthy.current
  · exact budget
  · simp only [reload,snapshot,Option.isSome_some]
  · intro stored found
    rw [snapshot] at found
    cases Option.some.inj found
    refine ⟨_,reload,rfl,rfl,rfl,healthy.current,valid,?_,fresh,Or.inl ⟨before,binding,grants,current⟩⟩
    intro cut impossible
    cases impossible

theorem receive_offer_profile (s : State) (candidate : Candidate) (profile : Profile) (healthy : ProfileHealthy s) :
    ProfileHealthy (receive s (.offer candidate profile)).state := by
  by_cases valid : profile.valid candidate.grants = true
  · simp only [receive,offerProfile,ite_eq_left valid,publish,finish_offer]
    rcases offer_core_cases s.core candidate with rejected | accepted
    · obtain ⟨error,different,equal⟩ := rejected
      rw [equal]
      have optionalDifferent : (some error : Option Error) ≠ some Error.appContractFault := by
        intro equal
        exact different (Option.some.inj equal)
      have notFault : (some error != some Error.appContractFault) = true := by
        simpa only [bne_iff_ne] using optionalDifferent
      simpa only [reject,Option.isSome_some,ite_true,adoptCore,notFault,Bool.and_self] using healthy
    · obtain ⟨equal,empty,live,fresh⟩ := accepted
      rw [equal]
      simp only [offeredResult,ok,Option.isSome_none,Bool.false_eq_true,ite_false]
      refine offer_profile_state s _ candidate profile healthy valid fresh ?_ ?_ ?_ ?_ ?_ rfl ?_
      · rfl
      · rfl
      · rfl
      · rfl
      · exact profile_after_same_binding s _ rfl
      · exact Nat.min_le_right _ _
  · simp only [receive,offerProfile,ite_eq_right valid]
    exact healthy
end LakeportSession.Supervisor.Driver
