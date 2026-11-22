import LakeportSession.Supervisor.DriverRetryIssueCopy
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Closed proof normal forms for the metadata update after actual publication.
These do not replace the executable handlers; each use requires their equality. -/
def observerIssueImage (before : State) (published : Result) (flight : Flight) (count : Nat) : Result :=
  {published with state := {published.state with drainsLeft := before.drainsLeft - 1,retries := {published.state.retries with drain := some ⟨flight.token,count,.flying⟩}}}
def deliveryIssueImage (published : Result) (origin : OriginId) (flight : Flight) (count : Nat) : Result :=
  {published with state := {published.state with retries := {published.state.retries with delivery := some ⟨origin,flight.token,count,.flying⟩}}}
def copyIssueImage (published : Result) (origin : OriginId) (copy : Copy) (count : Nat) : Result :=
  {published with state := {published.state with retries := {published.state.retries with copy := some ⟨origin,copy.token,count,.flying⟩}}}

theorem observer_issue_image_evidence (s : State) (flight : Flight) (count : Nat)
    (success : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).error = none)
    (pending : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).state.core.flight = some flight)
    (image : startDrain s = observerIssueImage s (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))) flight count) :
    ManagedIssueEvidence s .observer (.internal .drain) (observerRetryRecord ⟨flight.token,count,.flying⟩) := by
  obtain ⟨token,emitted,frontier⟩ := observer_managed_issue_fields s flight success pending
  refine ⟨rfl,token,?_,?_,?_⟩
  · change .call flight.token ∈ (startDrain s).directives
    rw [image]
    exact emitted
  · change (startDrain s).error = none
    rw [image]
    exact success
  · change (startDrain s).state.core.nextNonce = s.core.nextNonce + 1
    rw [image]
    exact frontier

theorem delivery_issue_image_evidence (s : State) (origin : OriginId) (flight : Flight) (count : Nat)
    (success : (publish s (deliveryCore s.core origin)).error = none)
    (pending : (publish s (deliveryCore s.core origin)).state.core.flight = some flight)
    (image : startDelivery s origin = deliveryIssueImage (publish s (deliveryCore s.core origin)) origin flight count) :
    ManagedIssueEvidence s .delivery (.internal (.delivery origin)) (originRetryRecord ⟨origin,flight.token,count,.flying⟩) := by
  obtain ⟨token,emitted,frontier⟩ := delivery_managed_issue_fields s origin flight success pending
  refine ⟨⟨origin,rfl,rfl⟩,token,?_,?_,?_⟩
  · change .call flight.token ∈ (startDelivery s origin).directives
    rw [image]
    exact emitted
  · change (startDelivery s origin).error = none
    rw [image]
    exact success
  · change (startDelivery s origin).state.core.nextNonce = s.core.nextNonce + 1
    rw [image]
    exact frontier

theorem copy_issue_image_evidence (s : State) (origin : OriginId) (copy : Copy) (count : Nat)
    (success : (publish s (requestCopy s.core origin)).error = none)
    (pending : (publish s (requestCopy s.core origin)).state.core.copying = some copy)
    (image : startCopy s origin = copyIssueImage (publish s (requestCopy s.core origin)) origin copy count) :
    ManagedIssueEvidence s .copy (.internal (.copy origin)) (originRetryRecord ⟨origin,copy.token,count,.flying⟩) := by
  obtain ⟨token,original,emitted,frontier⟩ := copy_managed_issue_fields s origin copy success pending
  refine ⟨⟨origin,rfl,rfl⟩,token,?_,?_,?_⟩
  · refine ⟨copy,rfl,congrArg some original,?_⟩
    change .copyPayload copy ∈ (startCopy s origin).directives
    rw [image]
    exact emitted
  · change (startCopy s origin).error = none
    rw [image]
    exact success
  · change (startCopy s origin).state.core.nextNonce = s.core.nextNonce + 1
    rw [image]
    exact frontier
end LakeportSession.Supervisor.Driver
