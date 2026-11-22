import LakeportSession.Supervisor.DriverCopyPayloadSites
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem request_copy_emission (s : Supervisor.State) (origin : OriginId) (copy : Copy)
    (emitted : .copyPayload copy ∈ (requestCopy s origin).directives) :
    (requestCopy s origin).error = none ∧ (requestCopy s origin).state.copying = some copy := by
  unfold requestCopy at emitted ⊢
  repeat' first
    | (solve | cases emitted)
    | split at emitted
    | dsimp only at emitted
  all_goals
    simp only [ok,List.mem_singleton,Directive.copyPayload.injEq] at emitted
    subst copy
    simp_all [ok]

theorem publish_copy_emission (s : State) (origin : OriginId) (copy : Copy)
    (emitted : .copyPayload copy ∈ (publish s (requestCopy s.core origin)).directives) :
    (publish s (requestCopy s.core origin)).error = none ∧
      (publish s (requestCopy s.core origin)).state.core.copying = some copy := by
  let raw := requestCopy s.core origin
  have normal := finish_authority_normal s.core raw 0 (.copyPayload copy) copy.token.binding emitted rfl
  have source := finish_authority_source s.core raw 0 (.copyPayload copy) copy.token.binding emitted rfl
  obtain ⟨success,stored⟩ := request_copy_emission s.core origin copy source
  have succeeded : (publish s raw).error = none := by
    change (finishCore s.core raw 0).error = none
    simp only [finishCore,ite_eq_right normal.1,normal.2]
    exact success
  have state := finish_authority_state s.core raw 0 (.copyPayload copy) copy.token.binding emitted rfl
  refine ⟨succeeded,?_⟩
  rw [publish_core,state]
  exact stored

def CopyCallLink (result : Result) (copy : Copy) : Prop :=
  ∃ retry, result.state.retries.copy = some retry ∧ retry.attempt = copy.token ∧ retry.origin = copy.origin ∧ retry.status = .flying

theorem start_copy_call_link (s : State) (origin : OriginId) (copy : Copy)
    (emitted : .copyPayload copy ∈ (startCopy s origin).directives) : CopyCallLink (startCopy s origin) copy := by
  unfold CopyCallLink
  simp only [startCopy] at emitted ⊢
  repeat' first
    | (solve | cases emitted)
    | split at emitted
    | dsimp only at emitted
  all_goals obtain ⟨success,stored⟩ := publish_copy_emission s origin copy emitted
  all_goals simp_all
  all_goals
    have source := finish_authority_source s.core (requestCopy s.core origin) 0 (.copyPayload _) _ emitted rfl
    unfold requestCopy at source
    repeat' first
      | (solve | cases source)
      | split at source
      | dsimp only at source
    all_goals
      simp only [ok,List.mem_singleton,Directive.copyPayload.injEq] at source
      rw [source]

/-- Full retained Copy or actual currently flying copy intent. This is the
creation half; preservation of an inherited flying intent is separate. -/
theorem event_copy_intent_origin (s : State) (event : Event) (copy : Copy)
    (pending : (eventStep s event).state.core.copying = some copy) :
    s.core.copying = some copy ∨ CopyCallLink (eventStep s event) copy := by
  rcases event_copy_origin s event copy pending with inherited | emitted
  · exact Or.inl inherited
  · obtain ⟨origin,site⟩ := event_copy_payload_site s event copy emitted
    rw [site] at emitted ⊢
    exact Or.inr (start_copy_call_link s origin copy emitted)
end LakeportSession.Supervisor.Driver
