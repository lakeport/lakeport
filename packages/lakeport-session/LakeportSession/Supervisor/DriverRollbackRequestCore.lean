import LakeportSession.Supervisor.DriverRemountRequests
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem publish_rollback_image_request (s : State) (raw : Supervisor.Result) (reload : Reload)
    (image : raw.state = rollbackImage s.core reload)
    (permitted : (raw.error.isSome && raw.error != some .appContractFault) = false)
    (token : Token) (origins : List OriginId)
    (tokenEqual : token = rollbackToken s.core reload) (originsEqual : origins = [])
    (emitted : .remount token origins ∈ (publish s raw).directives) :
    ∃ pub, peekRemount (publish s raw).state token = some ⟨token,pub,[]⟩ ∧
      pub.origins = [] ∧ origins = [] := by
  have normal := finish_authority_normal s.core raw 0 (.remount token origins) token.binding emitted rfl
  have finalState := finish_authority_state s.core raw 0 (.remount token origins) token.binding emitted rfl
  have ordinary : ((finishCore s.core raw).error.isSome && (finishCore s.core raw).error != some .appContractFault) = false := by
    simp only [finishCore,ite_eq_right normal.1,normal.2]
    exact permitted
  have binding : (finishCore s.core raw).state.binding = rollbackBinding s.core reload := by
    rw [finalState]
    dsimp only [withRetirements,recordTargetHistories]
    rw [image]
    rfl
  have awaiting : (publish s raw).state.core.awaiting = some (rollbackPublication s.core reload) := by
    rw [publish_core,finalState]
    dsimp only [withRetirements,recordTargetHistories]
    rw [image]
    rfl
  have remountToken : (publish s raw).state.core.remountToken = some token := by
    rw [publish_core,finalState]
    dsimp only [withRetirements,recordTargetHistories]
    rw [image,tokenEqual]
    rfl
  have barrier : (publish s raw).state.core.remountBarrier = true := by
    rw [publish_core,finalState]
    dsimp only [withRetirements,recordTargetHistories]
    rw [image]
    rfl
  have changed : ((finishCore s.core raw).state.binding != s.core.binding) = true := by
    rw [binding]
    apply bne_iff_ne.mpr
    intro equal
    have route := congrArg (fun b : Binding => b.route.value) equal
    dsimp only [rollbackBinding] at route
    omega
  have issuedCondition : ((finishCore s.core raw).state.remountBarrier && (finishCore s.core raw).state.remountToken.isSome) = true := by
    rw [finalState]
    dsimp only [withRetirements,recordTargetHistories]
    rw [image]
    rfl
  have leg : (publish s raw).state.remountLeg = .issued := by
    simp only [publish,adoptCore,ordinary,Bool.false_eq_true,ite_false,changed,ite_true,issuedCondition]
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

end LakeportSession.Supervisor.Driver
