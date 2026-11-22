import LakeportSession.Supervisor.DriverProfileView
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem precandidate_some (s : Supervisor.State) (token : Token) (candidate : Candidate)
    (admitted : precandidatePending s token = some candidate) :
    ∃ reload flight, s.reload = some reload ∧ s.flight = some flight ∧ candidate = reload.candidate ∧
      flight.token = token ∧ paused s = false ∧ reload.oldBinding = s.binding ∧
      candidate.instanceId ≠ s.binding.instanceId ∧
      token.binding = {s.binding with instanceId := candidate.instanceId} ∧
      ((s.phase = .offered ∧ token.purpose = .load) ∨ (s.phase = .checkpointed ∧ token.purpose = .rebuild)) := by
  unfold precandidatePending at admitted
  cases hr : s.reload with
  | none => simp [hr] at admitted
  | some reload =>
    cases hf : s.flight with
    | none => simp [hr,hf] at admitted
    | some flight =>
      simp only [hr,hf] at admitted
      split at admitted
      · rename_i checks
        cases Option.some.inj admitted
        simp only [Bool.and_eq_true,Bool.or_eq_true,beq_iff_eq,bne_iff_ne,Bool.not_eq_true'] at checks
        exact ⟨reload,flight,rfl,rfl,rfl,checks.1.1.1.1.1,checks.1.1.1.1.2,checks.1.1.1.2,
          checks.1.1.2,checks.1.2,checks.2⟩
      · cases admitted

theorem precandidate_not_active (s : Supervisor.State) (token : Token) (candidate : Candidate)
    (admitted : precandidatePending s token = some candidate) : matching s token = false ∧ paused s = false ∧
      candidate.instanceId ≠ s.binding.instanceId := by
  obtain ⟨reload,flight,_,_,_,_,before,_,fresh,binding,_⟩ := precandidate_some s token candidate admitted
  have different : token.binding ≠ s.binding := by
    intro same
    have targetId := congrArg Binding.instanceId same
    rw [binding] at targetId
    exact fresh targetId
  refine ⟨?_,before,fresh⟩
  simp [matching,different]

theorem precandidate_none_legacy (s : Supervisor.State) (reply : Accepted)
    (absent : precandidatePending s reply.token = none) : acceptCore s reply = acceptReply s reply := by
  simp only [acceptCore,absent]

theorem precandidate_some_legacy_stale (s : Supervisor.State) (reply : Accepted) (candidate : Candidate)
    (admitted : precandidatePending s reply.token = some candidate) : acceptReply s reply = reject s .stale := by
  have notActive := (precandidate_not_active s reply.token candidate admitted).1
  simp only [acceptReply,notActive,Bool.not_false,ite_true]

def candidateCleanupState (s : Supervisor.State) (targetId : Nat) : Supervisor.State :=
  {s with flight := none,reload := none,phase := .serving,     quarantined := s.quarantined ++ [targetId],retiredInstances := s.retiredInstances ++ [targetId]}

theorem candidate_finished_frame (s : Supervisor.State) (reload : Reload) (nonce : Nat)
    (present : s.reload = some reload) (fresh : reload.candidate.instanceId ≠ s.binding.instanceId) :
    finishCore s (candidateFault s reload.candidate.instanceId) nonce =
      ⟨candidateCleanupState s reload.candidate.instanceId,some .appContractFault,
        [.quarantine reload.candidate.instanceId,.retire reload.candidate.instanceId],[]⟩ := by
  simp [finishCore,candidateFault,admitProposal,withRetirements,candidateRetirement,present,
    Ne.symm fresh,recordTargetHistories,quarantineIds,retirementIds,Directive.targetClass,
    targetsAllowed,targetAllowed,ordinaryDirectives,journalDirectives,LakeportSession.run,candidateCleanupState]

theorem accepted_candidate_finished_frame (s : Supervisor.State) (reply : Accepted) (candidate : Candidate) (nonce : Nat)
    (admitted : precandidatePending s reply.token = some candidate) :
    finishCore s (acceptCore s reply) nonce =
      ⟨candidateCleanupState s candidate.instanceId,some .appContractFault,
        [.quarantine candidate.instanceId,.retire candidate.instanceId],[]⟩ := by
  obtain ⟨reload,flight,present,_,same,_,_,_,fresh,_,_⟩ := precandidate_some s reply.token candidate admitted
  simp only [acceptCore,admitted]
  rw [same] at fresh ⊢
  exact candidate_finished_frame s reload nonce present fresh

theorem candidate_cleanup_barred (s : Supervisor.State) (targetId : Nat) (fresh : targetId ≠ s.binding.instanceId) :
    barredInstance (candidateCleanupState s targetId) s.binding.instanceId = barredInstance s s.binding.instanceId := by
  simp [barredInstance,candidateCleanupState,Ne.symm fresh]

theorem accepted_candidate_profile (s : State) (reply : Accepted) (candidate : Candidate)
    (admitted : precandidatePending s.core reply.token = some candidate) (healthy : ProfileHealthy s) :
    ProfileHealthy (acceptCall s reply).state := by
  have frame := accepted_candidate_finished_frame s.core reply candidate 0 admitted
  simp only [acceptCall,publish,frame,Option.isSome_some,ite_true]
  apply adopt_profile_clear s _ healthy rfl rfl rfl

def candidateRetryFilter (s : State) : Retries :=
  {s.retries with ack := s.retries.ack.filter (fun r => s.core.awaiting == some r.publication),     delivery := s.retries.delivery.filter (fun r => deliveryLive s.core r.origin),     copy := s.retries.copy.filter (fun r => eligible s.core.broker r.origin)}

def candidateCleanupDriver (s : State) (targetId : Nat) : State :=
  {s with core := candidateCleanupState s.core targetId,profileSnapshot := none,     retries := candidateRetryFilter s,drainsLeft := min s.drainsLeft s.profile.maxDrainChain,     remountLeg := if !s.core.remountBarrier then .none else s.remountLeg}

theorem adopt_candidate_frame (s : State) (targetId : Nat)
    (fresh : targetId ≠ s.core.binding.instanceId) (live : barredInstance s.core s.core.binding.instanceId = false) :
    adoptCore s ⟨candidateCleanupState s.core targetId,some .appContractFault,
      [.quarantine targetId,.retire targetId],[]⟩ = candidateCleanupDriver s targetId := by
  have barred : barredInstance (candidateCleanupState s.core targetId) s.core.binding.instanceId = false := by
    rw [candidate_cleanup_barred s.core targetId fresh,live]
  have profile := profile_after_same_binding s (candidateCleanupState s.core targetId) rfl
  have snapshot : snapshotAfter s (candidateCleanupState s.core targetId) = none := by
    simp [snapshotAfter,candidateCleanupState]
  simp only [adoptCore,Option.isSome_some,bne_self_eq_false,Bool.and_false,Bool.false_eq_true,ite_false]
  rw [profile,snapshot]
  have binding : (candidateCleanupState s.core targetId).binding = s.core.binding := rfl
  rw [binding,barred]
  simp only [candidateCleanupState,bne_self_eq_false,Bool.false_or,Bool.false_and,Bool.false_eq_true,ite_false]
  rfl

theorem accepted_candidate_driver_frame (s : State) (reply : Accepted) (candidate : Candidate)
    (admitted : precandidatePending s.core reply.token = some candidate)
    (live : barredInstance s.core s.core.binding.instanceId = false) :
    acceptCall s reply = ⟨candidateCleanupDriver s candidate.instanceId,some .appContractFault,
      [.quarantine candidate.instanceId,.retire candidate.instanceId],[],.continue⟩ := by
  have core := accepted_candidate_finished_frame s.core reply candidate 0 admitted
  have fresh := (precandidate_not_active s.core reply.token candidate admitted).2.2
  simp only [acceptCall,publish,core,Option.isSome_some,ite_true]
  rw [adopt_candidate_frame s candidate.instanceId fresh live]

theorem candidate_drain_budget_frame (s : State) (targetId : Nat) (healthy : ProfileHealthy s) :
    (candidateCleanupDriver s targetId).drainsLeft = s.drainsLeft :=
  Nat.min_eq_left healthy.drainBound
end LakeportSession.Supervisor.Driver
