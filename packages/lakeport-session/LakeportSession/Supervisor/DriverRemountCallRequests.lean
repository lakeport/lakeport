import LakeportSession.Supervisor.DriverBeginRequests
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem remount_begin_barrier (s : Supervisor.State) (token : Token)
    (emitted : .call token ∈ (beginCall s .remount ByteArray.empty controlGrant).directives) : s.remountBarrier = false := by
  cases barrier : s.remountBarrier with
  | false => rfl
  | true =>
    have blocked : beginCall s .remount ByteArray.empty controlGrant = reject s .busy := by simp [beginCall,barrier]
    rw [blocked] at emitted
    cases emitted

theorem remount_call_source (s : Supervisor.State) (pub : Publication) (token : Token)
    (emitted : .call token ∈ (presentationFailedCore s pub).directives) :
    token = flightToken s .remount ∧
      presentationFailedCore s pub = ok (callImage s .remount ByteArray.empty controlGrant) [.call (flightToken s .remount)] ∧
      s.awaiting = some pub ∧ pub.binding = s.binding ∧ paused s = false ∧ s.remountBarrier = false := by
  unfold presentationFailedCore at emitted
  split at emitted
  · cases emitted
  · rename_i scope
    split at emitted
    · exact False.elim (all_contexts_no_authority s _ (TargetPolicy.fault_allowed s) (.call token) token.binding emitted rfl)
    · rename_i attempt
      obtain ⟨tokenEqual,beginEqual,phase⟩ := begin_call_source s .remount ByteArray.empty controlGrant token emitted
      have barrier := remount_begin_barrier s token emitted
      refine ⟨tokenEqual,?_,?_,?_,phase,barrier⟩
      · simp only [presentationFailedCore,ite_eq_right scope,ite_eq_right attempt,beginEqual]
      · simp_all
      · simp_all

theorem receive_remount_call_request (s : State) (pub : Publication) (token : Token)
    (emitted : .call token ∈ (receive s (.presentationFailed pub)).directives) :
    peekRequest (receive s (.presentationFailed pub)).state token = some ⟨token,.effectsDenied,.remountPrepare pub⟩ := by
  let raw := presentationFailedCore s.core pub
  have source := finish_authority_source s.core raw 0 (.call token) token.binding emitted rfl
  obtain ⟨tokenEqual,rawEqual,pending,pubBinding,phase,barrier⟩ := remount_call_source s.core pub token source
  change raw = ok (callImage s.core .remount ByteArray.empty controlGrant) [.call (flightToken s.core .remount)] at rawEqual
  have finalState := finish_authority_state s.core raw 0 (.call token) token.binding emitted rfl
  have binding : (publish s raw).state.core.binding = s.core.binding := by rw [publish_core,finalState,rawEqual]; rfl
  have awaiting : (publish s raw).state.core.awaiting = some pub := by rw [publish_core,finalState,rawEqual]; exact pending
  have inactive : paused (publish s raw).state.core = false := by rw [publish_core,finalState,rawEqual]; exact phase
  have noBarrier : (publish s raw).state.core.remountBarrier = false := by rw [publish_core,finalState,rawEqual]; exact barrier
  have flight : (publish s raw).state.core.flight = some ⟨token,controlGrant,callReservation .remount controlGrant,ByteArray.empty,none⟩ := by
    rw [publish_core,finalState,rawEqual,tokenEqual]
    rfl
  have tokenBinding : token.binding = (publish s raw).state.core.binding := by rw [binding,tokenEqual]; rfl
  have purpose : token.purpose = .remount := by rw [tokenEqual]; rfl
  have publicationBinding : pub.binding = (publish s raw).state.core.binding := pubBinding.trans binding.symm
  have unbarred := finish_no_barred_target s.core raw 0 (.call token) token.binding emitted rfl
  have live : barredInstance (publish s raw).state.core token.binding.instanceId = false := by
    rw [publish_core]
    simpa only [barredInstance,List.contains_eq_mem,decide_eq_false_iff_not,Bool.or_eq_false_iff] using unbarred
  have request : requestArgs (publish s raw).state ⟨token,controlGrant,callReservation .remount controlGrant,ByteArray.empty,none⟩ = some (.remountPrepare pub) := by
    simp only [requestArgs,purpose,tokenBinding,beq_self_eq_true,inactive,Bool.not_false,noBarrier,Bool.true_and,awaiting,publicationBinding,Option.isNone_none]
    rfl
  change peekRequest (publish s raw).state token = _
  simp only [peekRequest,flight,bne_self_eq_false,live,Bool.false_or,Bool.false_eq_true,ite_false,authorityFor,purpose,beq_self_eq_true,Bool.not_true,request,Option.map_some]

end LakeportSession.Supervisor.Driver
