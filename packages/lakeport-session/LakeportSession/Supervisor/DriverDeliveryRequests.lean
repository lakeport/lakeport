import LakeportSession.Supervisor.DriverDeliverySource
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation

theorem delivery_bytes_self (bytes : ByteArray) : (bytes == bytes) = true := by
  change (bytes.data == bytes.data) = true
  exact beq_self_eq_true _

theorem publish_delivery_call_request (s : State) (id : OriginId) (token : Token)
    (authority : GrantAuthority s.core) (lifecycle : Lifecycle s.core.broker)
    (emitted : .call token ∈ (publish s (deliveryCore s.core id)).directives) :
    ∃ owner payload, s.core.owned.find? (fun o => o.origin == id) = some owner ∧
      completionFor s.core.broker id = some payload ∧
      peekRequest (publish s (deliveryCore s.core id)).state token =
        some ⟨token,.domain owner.grant,.delivery id payload owner.grant⟩ := by
  let raw := deliveryCore s.core id
  have source := finish_authority_source s.core raw 0 (.call token) token.binding emitted rfl
  obtain ⟨owner,payload,owned,completed,tokenEqual,rawEqual,phase,noOrphan,noDelivery⟩ := delivery_call_source s.core id token source
  change raw = ok (deliveryImage s.core owner payload id) [.call (flightToken s.core .delivery)] at rawEqual
  have origin : owner.origin = id := beq_iff_eq.mp (List.find?_some (p := fun o : Owned => o.origin == id) owned)
  have included := authority.serving phase owner (List.mem_of_find?_eq_some owned)
    (by rw [origin]; exact completed_open s.core id payload lifecycle completed noDelivery)
    (by rw [origin]; exact noOrphan)
  have fields := delivery_image_fields s.core owner payload id phase
  have finalState := finish_authority_state s.core raw 0 (.call token) token.binding emitted rfl
  have binding : (publish s raw).state.core.binding = s.core.binding := by rw [publish_core,finalState,rawEqual]; exact fields.1
  have grants : (publish s raw).state.core.grants = s.core.grants := by rw [publish_core,finalState,rawEqual]; exact fields.2.1
  have flight : (publish s raw).state.core.flight = some ⟨token,owner.grant,callReservation .delivery owner.grant,payload.body,some id⟩ := by
    rw [publish_core,finalState,rawEqual,tokenEqual]
    exact fields.2.2.1
  have broker : (publish s raw).state.core.broker = s.core.broker := by rw [publish_core,finalState,rawEqual]; rfl
  have owners : (publish s raw).state.core.owned = s.core.owned := by rw [publish_core,finalState,rawEqual]; exact fields.2.2.2.2.1
  have inactive : paused (publish s raw).state.core = false := by rw [publish_core,finalState,rawEqual]; exact fields.2.2.2.2.2
  have dispositions : (publish s raw).state.core.dispositions = s.core.dispositions := by
    rw [publish_core,finalState,rawEqual]
    unfold deliveryImage invalidateCut
    split <;> rfl
  have tokenBinding : token.binding = (publish s raw).state.core.binding := by rw [binding,tokenEqual]; rfl
  have actualPurpose : token.purpose = .delivery := by rw [tokenEqual]; rfl
  have authorized : (publish s raw).state.core.grants.contains owner.grant = true := by
    rw [grants]; exact List.contains_iff_mem.mpr included
  have unbarred := finish_no_barred_target s.core raw 0 (.call token) token.binding emitted rfl
  have live : barredInstance (publish s raw).state.core token.binding.instanceId = false := by
    rw [publish_core]
    simpa only [barredInstance,List.contains_eq_mem,decide_eq_false_iff_not,Bool.or_eq_false_iff] using unbarred
  have sourceLive : deliveryLive s.core id = true := delivery_success_live s.core id (by change raw.error = none; rw [rawEqual]; rfl)
  have postLive : deliveryLive (publish s raw).state.core id = true := by
    simpa only [deliveryLive,broker,owners,dispositions] using sourceLive
  have copiedOwner : ((publish s raw).state.core.owned.any fun o => o.origin == id && o.grant == owner.grant) = true := by
    rw [owners]
    exact List.any_eq_true.mpr ⟨owner,List.mem_of_find?_eq_some owned,
      by simp only [List.find?_some (p := fun o : Owned => o.origin == id) owned,beq_self_eq_true,Bool.and_self]⟩
  have request : requestArgs (publish s raw).state ⟨token,owner.grant,callReservation .delivery owner.grant,payload.body,some id⟩ =
      some (.delivery id payload owner.grant) := by
    simp only [requestArgs,actualPurpose,tokenBinding,beq_self_eq_true,inactive,Bool.not_false,
      broker,completed,postLive,delivery_bytes_self,copiedOwner,Bool.and_self,ite_true]
  refine ⟨owner,payload,owned,completed,?_⟩
  change peekRequest (publish s raw).state token = _
  simp only [peekRequest,flight,bne_self_eq_false,live,Bool.false_or,Bool.false_eq_true,ite_false,
    authorityFor,actualPurpose,authorized,Bool.not_true,request,Option.map_some]
theorem delivery_call_request (s : State) (id : OriginId) (token : Token)
    (authority : GrantAuthority s.core) (lifecycle : Lifecycle s.core.broker)
    (emitted : .call token ∈ (startDelivery s id).directives) :
    ∃ owner payload, s.core.owned.find? (fun o => o.origin == id) = some owner ∧
      completionFor s.core.broker id = some payload ∧
      peekRequest (startDelivery s id).state token =
        some ⟨token,.domain owner.grant,.delivery id payload owner.grant⟩ := by
  have published := publish_delivery_call_request s id token authority lifecycle
  simp only [startDelivery] at emitted ⊢
  repeat' first
    | exact published emitted
    | (solve | cases emitted)
    | split at emitted
    | dsimp only at emitted
  all_goals simp_all
  all_goals
    obtain ⟨owner,payload,stored,completed,query⟩ := published
    refine ⟨owner,payload,stored,completed,?_⟩
    exact (request_metadata_frame (publish s (deliveryCore s.core id)).state _ token rfl rfl rfl).trans query

theorem boot_trace_delivery_request (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (id : OriginId) (token : Token)
    (emitted : .call token ∈ (executeInternal (trace initial events) (.delivery id)).directives) :
    ∃ owner payload, (trace initial events).core.owned.find? (fun o => o.origin == id) = some owner ∧
      completionFor (trace initial events).core.broker id = some payload ∧
      peekRequest (executeInternal (trace initial events) (.delivery id)).state token =
        some ⟨token,.domain owner.grant,.delivery id payload owner.grant⟩ :=
  delivery_call_request (trace initial events) id token
    (boot_trace_grant_authority binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted)
    (boot_trace_lifecycle binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted) emitted

end LakeportSession.Supervisor.Driver
