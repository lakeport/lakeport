import LakeportSession.Supervisor.DriverDomainCallLinks
import LakeportSession.Supervisor.DriverAckCallLinks
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem start_ack_call_purpose (s : State) (pub : Publication) (remount : Option Token) (token : Token)
    (emitted : .call token ∈ (startAck s pub remount).directives) : token.purpose = .presentationAck := by
  simp only [startAck] at emitted
  repeat' first
    | exact publish_call_purpose s _ 0 .presentationAck (ack_call_purpose s.core pub) token emitted
    | (solve | cases emitted)
    | split at emitted
    | dsimp only at emitted

theorem retry_ack_call_purpose (s : State) (token : Token)
    (emitted : .call token ∈ (retryAck s).directives) : token.purpose = .presentationAck := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored] at emitted; cases emitted
  | some previous =>
    simp only [retryAck,stored] at emitted
    repeat' first
      | exact publish_call_purpose s _ 0 .presentationAck (ack_call_purpose s.core previous.publication) token emitted
      | (solve | cases emitted)
      | split at emitted
      | dsimp only at emitted

theorem start_drain_call_purpose (s : State) (token : Token)
    (emitted : .call token ∈ (startDrain s).directives) : token.purpose = .drainObserver := by
  simp only [startDrain] at emitted
  repeat' first
    | exact publish_call_purpose s _ 0 .drainObserver (observer_call_purpose s.core s.core.binding s.profile.observerGrant) token emitted
    | (solve | cases emitted)
    | split at emitted
    | dsimp only at emitted

theorem start_delivery_call_purpose (s : State) (origin : OriginId) (token : Token)
    (emitted : .call token ∈ (startDelivery s origin).directives) : token.purpose = .delivery := by
  simp only [startDelivery] at emitted
  repeat' first
    | exact publish_call_purpose s _ 0 .delivery (delivery_call_purpose s.core origin) token emitted
    | (solve | cases emitted)
    | split at emitted
    | dsimp only at emitted

/-- These are classifications of emitted work, not a scheduler or permission oracle. -/
def ManagedPurpose (purpose : Purpose) : Prop := purpose = .drainObserver ∨ purpose = .delivery

theorem external_call_not_managed (s : State) (message : External) (token : Token)
    (emitted : .call token ∈ (receive s message).directives) : ¬ManagedPurpose token.purpose := by
  cases message
  case input binding bytes =>
    simp only [receive] at emitted
    repeat' first
      | (solve | have equal := publish_call_purpose s _ 0 .input (input_call_purpose s.core binding bytes s.profile.inputGrant) token emitted; simp [ManagedPurpose,equal])
      | split at emitted
      | dsimp only at emitted
  case presentationFailed pub =>
    have equal := publish_call_purpose s _ 0 .remount (remount_call_purpose s.core pub) token emitted
    simp [ManagedPurpose,equal]
  case hostAck pub =>
    have equal := start_ack_call_purpose s pub none token emitted
    simp [ManagedPurpose,equal]
  case remounted remount =>
    simp only [receive] at emitted
    repeat' first
      | (solve | have equal := start_ack_call_purpose s _ (some remount) token emitted; simp [ManagedPurpose,equal])
      | (solve | cases emitted)
      | split at emitted
      | dsimp only at emitted
  case offer candidate profile =>
    simp only [receive] at emitted
    repeat' first
      | (solve | have equal := publish_call_purpose s _ 0 .load (offer_call_purpose s.core candidate) token emitted; simp [ManagedPurpose,equal])
      | (solve | cases emitted)
      | split at emitted
      | dsimp only at emitted
  case checkpoint oldToken checkpoint =>
    have equal := publish_call_purpose s _ 0 .rebuild (checkpoint_call_purpose s.core oldToken checkpoint) token emitted
    simp [ManagedPurpose,equal]
  all_goals
    exact False.elim (receive_call_absent_other s _ (by simp [ExternalCallSite]) token emitted)

theorem internal_managed_call_site (s : State) (intent : Internal) (token : Token)
    (emitted : .call token ∈ (executeInternal s intent).directives)
    (managed : ManagedPurpose token.purpose) :
    (intent = .drain ∧ token.purpose = .drainObserver) ∨
      (∃ origin, intent = .delivery origin ∧ token.purpose = .delivery) := by
  cases intent
  case ack =>
    have equal := retry_ack_call_purpose s token emitted
    simp [ManagedPurpose,equal] at managed
  case drain => exact Or.inl ⟨rfl,start_drain_call_purpose s token emitted⟩
  case delivery origin => exact Or.inr ⟨origin,rfl,start_delivery_call_purpose s origin token emitted⟩
  case cut id =>
    simp only [executeInternal] at emitted
    repeat' first
      | (solve | have equal := publish_call_purpose s _ 0 .checkpoint (cut_call_purpose s.core) token emitted; simp [ManagedPurpose,equal] at managed)
      | (solve | cases emitted)
      | split at emitted
      | dsimp only at emitted
  all_goals exact False.elim (internal_call_absent_other s _ (by simp [InternalCallSite]) token emitted)

theorem event_managed_call_site (s : State) (event : Event) (token : Token)
    (emitted : .call token ∈ (eventStep s event).directives)
    (managed : ManagedPurpose token.purpose) :
    (event = .internal .drain ∧ token.purpose = .drainObserver) ∨
      (∃ origin, event = .internal (.delivery origin) ∧ token.purpose = .delivery) := by
  cases event with
  | external message => exact False.elim (external_call_not_managed s message token emitted managed)
  | internal intent =>
    rcases internal_managed_call_site s intent token emitted managed with ⟨same,purpose⟩ | ⟨origin,same,purpose⟩
    · exact Or.inl ⟨congrArg Event.internal same,purpose⟩
    · exact Or.inr ⟨origin,congrArg Event.internal same,purpose⟩
end LakeportSession.Supervisor.Driver
