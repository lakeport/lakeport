import LakeportSession.Supervisor.DriverRetryObserverDelta
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Proof normal form after the delivery class has selected its retained origin. -/
def deliveryIssueContinuation (s : State) (origin : OriginId) (count : Nat) : Result :=
  let result := publish s (deliveryCore s.core origin)
  if result.error.isSome then result
  else match result.state.core.flight with
  | none => result
  | some flight => deliveryIssueImage result origin flight count

theorem delivery_continuation_record_delta (s : State) (origin : OriginId) (count : Nat) (retry : ManagedRetryRecord)
    (retained : managedRetry (deliveryIssueContinuation s origin count).state .delivery = some retry) :
    managedRetry s .delivery = some retry ∨ ∃ flight,
      (publish s (deliveryCore s.core origin)).error = none ∧ (publish s (deliveryCore s.core origin)).state.core.flight = some flight ∧
      deliveryIssueContinuation s origin count = deliveryIssueImage (publish s (deliveryCore s.core origin)) origin flight count ∧
      retry = originRetryRecord ⟨origin,flight.token,count,.flying⟩ := by
  simp only [deliveryIssueContinuation] at retained
  split at retained
  · exact Or.inl (publish_managed_record s (deliveryCore s.core origin) 0 .delivery retry retained)
  · rename_i positive
    cases stored : (publish s (deliveryCore s.core origin)).state.core.flight with
    | none =>
      simp only [stored] at retained
      exact Or.inl (publish_managed_record s (deliveryCore s.core origin) 0 .delivery retry retained)
    | some flight =>
      simp only [stored,deliveryIssueImage,managedRetry,Option.map_some,Option.some.injEq] at retained
      have success : (publish s (deliveryCore s.core origin)).error = none := by
        cases error : (publish s (deliveryCore s.core origin)).error with
        | none => rfl
        | some fault => rw [error] at positive; cases positive rfl
      refine Or.inr ⟨flight,success,rfl,?_,retained.symm⟩
      simp only [deliveryIssueContinuation,ite_eq_right positive,stored]

theorem delivery_born_image (s : State) (origin : OriginId) (flight : Flight)
    (previous : s.retries.delivery = none) (success : (publish s (deliveryCore s.core origin)).error = none)
    (pending : (publish s (deliveryCore s.core origin)).state.core.flight = some flight)
    (image : startDelivery s origin = deliveryIssueImage (publish s (deliveryCore s.core origin)) origin flight 1) :
    ManagedBorn s .delivery (.internal (.delivery origin)) (originRetryRecord ⟨origin,flight.token,1,.flying⟩) := by
  refine ⟨?_,rfl,rfl,delivery_issue_image_evidence s origin flight 1 success pending image⟩
  simp only [managedRetry,previous,Option.map_none]

theorem delivery_reissued_image (s : State) (origin : OriginId) (previous : OriginRetry) (flight : Flight)
    (stored : s.retries.delivery = some previous) (original : previous.origin = origin) (ready : previous.status = .ready)
    (within : previous.attemptsIssued < s.profile.maxDeliveryAttempts) (live : keyLive s previous.deliveryKey = true)
    (success : (publish s (deliveryCore s.core origin)).error = none) (pending : (publish s (deliveryCore s.core origin)).state.core.flight = some flight)
    (image : startDelivery s origin = deliveryIssueImage (publish s (deliveryCore s.core origin)) origin flight (previous.attemptsIssued + 1)) :
    ManagedReissued s .delivery (.internal (.delivery origin)) (originRetryRecord ⟨origin,flight.token,previous.attemptsIssued + 1,.flying⟩) := by
  have token := (delivery_managed_issue_fields s origin flight success pending).1
  refine ⟨originRetryRecord previous,previous.deliveryKey,?_,ready,within,delivery_retry_key_exact previous,live,?_,?_⟩
  · simp only [managedRetry,stored,Option.map_some]
  · change originRetryRecord ⟨origin,flight.token,previous.attemptsIssued + 1,.flying⟩ = _
    rw [token,←original]
    rfl
  · exact delivery_issue_image_evidence s origin flight (previous.attemptsIssued + 1) success pending image
end LakeportSession.Supervisor.Driver
