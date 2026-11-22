import LakeportSession.Supervisor.DriverBeginRequests
import LakeportSession.Supervisor.DriverProfileFlow
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem invalidated_call_fields (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant)
    (inactive : paused s = false) :
    (invalidateCut (callImage s purpose bytes grant)).binding = s.binding ∧
      (invalidateCut (callImage s purpose bytes grant)).grants = s.grants ∧
      (invalidateCut (callImage s purpose bytes grant)).flight = some ⟨flightToken s purpose,grant,callReservation purpose grant,bytes,none⟩ ∧
      paused (invalidateCut (callImage s purpose bytes grant)) = false := by
  unfold invalidateCut
  split
  · exact ⟨rfl,rfl,rfl,inactive⟩
  · exact ⟨rfl,rfl,rfl,rfl⟩

theorem publish_input_call_request (s : State) (binding : Binding) (bytes : ByteArray) (token : Token)
    (emitted : .call token ∈ (publish s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant))).directives) :
    peekRequest (publish s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant))).state token =
      some ⟨token,.domain s.profile.inputGrant,.input bytes s.profile.inputGrant⟩ := by
  let raw := Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)
  have source := finish_authority_source s.core raw 0 (.call token) token.binding emitted rfl
  obtain ⟨tokenEqual,rawEqual,included,phase⟩ := input_call_source s.core binding bytes s.profile.inputGrant token source
  change raw = ok (invalidateCut (callImage s.core .input bytes s.profile.inputGrant)) [.call (flightToken s.core .input)] at rawEqual
  have fields := invalidated_call_fields s.core .input bytes s.profile.inputGrant phase
  have finalState := finish_authority_state s.core raw 0 (.call token) token.binding emitted rfl
  have binding : (publish s raw).state.core.binding = s.core.binding := by rw [publish_core,finalState,rawEqual]; exact fields.1
  have grants : (publish s raw).state.core.grants = s.core.grants := by rw [publish_core,finalState,rawEqual]; exact fields.2.1
  have inactive : paused (publish s raw).state.core = false := by rw [publish_core,finalState,rawEqual]; exact fields.2.2.2
  have flight : (publish s raw).state.core.flight = some ⟨token,s.profile.inputGrant,callReservation .input s.profile.inputGrant,bytes,none⟩ := by
    rw [publish_core,finalState,rawEqual,tokenEqual]
    exact fields.2.2.1
  have rawBinding : raw.state.binding = s.core.binding := by rw [rawEqual]; exact fields.1
  have profile := publish_profile_binding s raw 0 rawBinding
  have tokenBinding : token.binding = (publish s raw).state.core.binding := by rw [binding,tokenEqual]; rfl
  have actualPurpose : token.purpose = .input := by rw [tokenEqual]; rfl
  have grantCheck : (s.profile.inputGrant == (publish s raw).state.profile.inputGrant) = true := by rw [profile]; exact beq_self_eq_true _
  have authorized : (publish s raw).state.core.grants.contains s.profile.inputGrant = true := by rw [grants]; exact included
  have unbarred := finish_no_barred_target s.core raw 0 (.call token) token.binding emitted rfl
  have live : barredInstance (publish s raw).state.core token.binding.instanceId = false := by
    rw [publish_core]
    simpa only [barredInstance,List.contains_eq_mem,decide_eq_false_iff_not,Bool.or_eq_false_iff] using unbarred
  have request : requestArgs (publish s raw).state ⟨token,s.profile.inputGrant,callReservation .input s.profile.inputGrant,bytes,none⟩ = some (.input bytes s.profile.inputGrant) := by
    simp only [requestArgs,actualPurpose,tokenBinding,beq_self_eq_true,inactive,Bool.not_false,Bool.true_and,grantCheck,Option.isNone_none]
    rfl
  change peekRequest (publish s raw).state token = _
  simp only [peekRequest,flight,bne_self_eq_false,live,Bool.false_or,Bool.false_eq_true,ite_false,authorityFor,actualPurpose,authorized,Bool.not_true,request,Option.map_some]

theorem publish_observer_call_request (s : State)  (token : Token)
    (emitted : .call token ∈ (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).directives) :
    peekRequest (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).state token =
      some ⟨token,.domain s.profile.observerGrant,.observer s.profile.observerGrant⟩ := by
  let raw := Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)
  have source := finish_authority_source s.core raw 0 (.call token) token.binding emitted rfl
  obtain ⟨tokenEqual,rawEqual,included,phase⟩ := observer_call_source s.core s.core.binding s.profile.observerGrant token source
  change raw = ok (invalidateCut (callImage s.core .drainObserver ByteArray.empty s.profile.observerGrant)) [.call (flightToken s.core .drainObserver)] at rawEqual
  have fields := invalidated_call_fields s.core .drainObserver ByteArray.empty s.profile.observerGrant phase
  have finalState := finish_authority_state s.core raw 0 (.call token) token.binding emitted rfl
  have binding : (publish s raw).state.core.binding = s.core.binding := by rw [publish_core,finalState,rawEqual]; exact fields.1
  have grants : (publish s raw).state.core.grants = s.core.grants := by rw [publish_core,finalState,rawEqual]; exact fields.2.1
  have inactive : paused (publish s raw).state.core = false := by rw [publish_core,finalState,rawEqual]; exact fields.2.2.2
  have flight : (publish s raw).state.core.flight = some ⟨token,s.profile.observerGrant,callReservation .drainObserver s.profile.observerGrant,ByteArray.empty,none⟩ := by
    rw [publish_core,finalState,rawEqual,tokenEqual]
    exact fields.2.2.1
  have rawBinding : raw.state.binding = s.core.binding := by rw [rawEqual]; exact fields.1
  have profile := publish_profile_binding s raw 0 rawBinding
  have tokenBinding : token.binding = (publish s raw).state.core.binding := by rw [binding,tokenEqual]; rfl
  have actualPurpose : token.purpose = .drainObserver := by rw [tokenEqual]; rfl
  have grantCheck : (s.profile.observerGrant == (publish s raw).state.profile.observerGrant) = true := by rw [profile]; exact beq_self_eq_true _
  have authorized : (publish s raw).state.core.grants.contains s.profile.observerGrant = true := by rw [grants]; exact included
  have unbarred := finish_no_barred_target s.core raw 0 (.call token) token.binding emitted rfl
  have live : barredInstance (publish s raw).state.core token.binding.instanceId = false := by
    rw [publish_core]
    simpa only [barredInstance,List.contains_eq_mem,decide_eq_false_iff_not,Bool.or_eq_false_iff] using unbarred
  have request : requestArgs (publish s raw).state ⟨token,s.profile.observerGrant,callReservation .drainObserver s.profile.observerGrant,ByteArray.empty,none⟩ = some (.observer s.profile.observerGrant) := by
    simp only [requestArgs,actualPurpose,tokenBinding,beq_self_eq_true,inactive,Bool.not_false,Bool.true_and,grantCheck,Option.isNone_none]
    rfl
  change peekRequest (publish s raw).state token = _
  simp only [peekRequest,flight,bne_self_eq_false,live,Bool.false_or,Bool.false_eq_true,ite_false,authorityFor,actualPurpose,authorized,Bool.not_true,request,Option.map_some]

end LakeportSession.Supervisor.Driver
