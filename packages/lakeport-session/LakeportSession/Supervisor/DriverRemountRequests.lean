import LakeportSession.Supervisor.DriverRequestAuthority
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def rollbackBinding (s : Supervisor.State) (reload : Reload) : Binding :=
  {reload.oldBinding with route := ⟨s.binding.route.value + 1⟩}
def rollbackToken (s : Supervisor.State) (reload : Reload) : Token :=
  ⟨rollbackBinding s reload,s.nextNonce,.remount⟩
def rollbackPublication (s : Supervisor.State) (reload : Reload) : Publication :=
  ⟨rollbackBinding s reload,s.appCommit,s.presentation,0,s.generation + 1,s.nextNonce,[]⟩
def rollbackImage (s : Supervisor.State) (reload : Reload) : Supervisor.State :=
  {s with binding := rollbackBinding s reload,artifact := reload.oldArtifact,grants := reload.oldGrants,phase := .serving,reload := none,flight := none,remountBarrier := true,remountToken := some (rollbackToken s reload),awaiting := some (rollbackPublication s reload),generation := s.generation + 1,nextNonce := s.nextNonce + 1,observerQueueEmpty := false,hostIdle := false}

theorem revert_request_source (s : Supervisor.State) (id : Nat) (token : Token) (origins : List OriginId)
    (emitted : .remount token origins ∈ (reloadStep s (.revert id)).directives) :
    ∃ reload, s.reload = some reload ∧
      reloadStep s (.revert id) = ok (rollbackImage s reload) [.remount (rollbackToken s reload) []] ∧
      token = rollbackToken s reload ∧ origins = [] := by
  cases retained : s.reload with
  | none => simp only [reloadStep,retained,reject,List.not_mem_nil] at emitted
  | some reload =>
    simp only [reloadStep,retained] at emitted
    split at emitted
    · cases emitted
    · rename_i phase
      split at emitted
      · cases emitted
      · rename_i live
        change Directive.remount token origins ∈ [Directive.remount (rollbackToken s reload) []] at emitted
        have equal := List.mem_singleton.mp emitted
        simp only [Directive.remount.injEq] at equal
        refine ⟨reload,rfl,?_,equal.1,equal.2⟩
        simp only [reloadStep,retained,ite_eq_right phase,ite_eq_right live]
        rfl

theorem publish_revert_remount_request (s : State) (id : Nat) (token : Token) (origins : List OriginId)
    (emitted : .remount token origins ∈ (publish s (reloadStep s.core (.revert id))).directives) :
    ∃ pub, peekRemount (publish s (reloadStep s.core (.revert id))).state token = some ⟨token,pub,[]⟩ ∧
      pub.origins = [] ∧ origins = [] := by
  let raw := reloadStep s.core (.revert id)
  have source := finish_authority_source s.core raw 0 (.remount token origins) token.binding emitted rfl
  obtain ⟨reload,retained,rawEqual,tokenEqual,originsEqual⟩ := revert_request_source s.core id token origins source
  change raw = ok (rollbackImage s.core reload) [.remount (rollbackToken s.core reload) []] at rawEqual
  have normal := finish_authority_normal s.core raw 0 (.remount token origins) token.binding emitted rfl
  have finalState := finish_authority_state s.core raw 0 (.remount token origins) token.binding emitted rfl
  have finalError : (finishCore s.core raw).error = none := by
    simp only [finishCore,ite_eq_right normal.1,normal.2]
    change raw.error = none
    rw [rawEqual]
    rfl
  have binding : (finishCore s.core raw).state.binding = rollbackBinding s.core reload := by
    rw [finalState,rawEqual]
    rfl
  have awaiting : (publish s raw).state.core.awaiting = some (rollbackPublication s.core reload) := by
    rw [publish_core,finalState,rawEqual]
    rfl
  have remountToken : (publish s raw).state.core.remountToken = some token := by
    rw [publish_core,finalState,rawEqual,tokenEqual]
    rfl
  have barrier : (publish s raw).state.core.remountBarrier = true := by
    rw [publish_core,finalState,rawEqual]
    rfl
  have changed : ((finishCore s.core raw).state.binding != s.core.binding) = true := by
    rw [binding]
    apply bne_iff_ne.mpr
    intro equal
    have route := congrArg (fun b : Binding => b.route.value) equal
    dsimp only [rollbackBinding] at route
    omega
  have leg : (publish s raw).state.remountLeg = .issued := by
    simp only [publish,adoptCore,finalError,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false,changed,ite_true]
    rw [finalState,rawEqual]
    rfl
  have unbarred := finish_no_barred_target s.core raw 0 (.remount token origins) token.binding emitted rfl
  have live : barredInstance (publish s raw).state.core token.binding.instanceId = false := by
    rw [publish_core]
    simpa only [barredInstance,List.contains_eq_mem,decide_eq_false_iff_not,Bool.or_eq_false_iff] using unbarred
  have bindingToken : token.binding = (publish s raw).state.core.binding := by
    rw [publish_core,binding,tokenEqual]
    rfl
  have currentLive : barredInstance (publish s raw).state.core (publish s raw).state.core.binding.instanceId = false := by
    rw [←bindingToken]
    exact live
  have tokenBinding : (token.binding == (publish s raw).state.core.binding) = true := beq_iff_eq.mpr bindingToken
  have purpose : token.purpose = .remount := by rw [tokenEqual]; rfl
  have first : firstLeg (publish s raw).state token = true := by
    simp only [firstLeg,leg,remountToken,beq_self_eq_true,Bool.true_and,tokenBinding,purpose,currentLive,Bool.not_false,barrier,awaiting,Option.any_some]
    simp [rollbackPublication,tokenEqual,rollbackToken]
  refine ⟨rollbackPublication s.core reload,?_,rfl,originsEqual⟩
  change peekRemount (publish s raw).state token = _
  simp only [peekRemount,first,Bool.not_true,Bool.false_eq_true,ite_false,awaiting,Option.map_some]
  rfl

theorem internal_revert_remount_request (s : State) (id : Nat) (token : Token) (origins : List OriginId)
    (emitted : .remount token origins ∈ (executeInternal s (.revertPending id)).directives) :
    ∃ pub, peekRemount (executeInternal s (.revertPending id)).state token = some ⟨token,pub,[]⟩ ∧
      pub.origins = [] ∧ origins = [] := by
  cases retained : s.profileSnapshot with
  | none =>
    simp only [executeInternal,retained] at emitted
    cases emitted
  | some snapshot =>
    simp only [executeInternal,retained] at emitted ⊢
    by_cases denied : (!snapshotMatches s snapshot) = true
    · simp only [ite_eq_left denied] at emitted
      cases emitted
    · simp only [ite_eq_right denied] at emitted ⊢
      exact publish_revert_remount_request s id token origins emitted

end LakeportSession.Supervisor.Driver
