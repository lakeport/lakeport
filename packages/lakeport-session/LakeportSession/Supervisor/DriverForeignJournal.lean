import LakeportSession.Supervisor.DriverForeignControls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem foreign_published (s next : Supervisor.State) (actions : List Action) (old : ForeignPurpose s)
    (published : publishActions s actions = some next) : ForeignPurpose next :=
  foreign_frame s next old (TargetPolicy.published_binding s next actions published)
    (Calls.published_fields s next actions published).1

theorem foreign_completion (s : Supervisor.State) (id : OriginId) (principal : Nat) (payload : Payload)
    (old : ForeignPurpose s) : ForeignPurpose (completion s id principal payload).state := by
  unfold completion
  repeat' first
    | (solve | exact foreign_frame s _ old rfl rfl)
    | split
    | dsimp only
  all_goals apply foreign_published s _ _ old
  all_goals assumption

theorem foreign_copy_request (s : Supervisor.State) (id : OriginId) (old : ForeignPurpose s) :
    ForeignPurpose (requestCopy s id).state := by
  unfold requestCopy
  repeat' first
    | (solve | exact foreign_frame s _ old rfl rfl)
    | split
    | dsimp only

theorem foreign_copied (s : Supervisor.State) (copy : Copy) (old : ForeignPurpose s) :
    ForeignPurpose (copied s copy).state := by
  unfold copied
  repeat' first
    | (solve | exact foreign_frame s _ old rfl rfl)
    | split
    | dsimp only

theorem foreign_invalidate (s : Supervisor.State) (old : ForeignPurpose s) :
    ForeignPurpose (invalidateCut s) := by
  unfold invalidateCut
  split <;> exact foreign_frame s _ old rfl rfl

theorem foreign_delivery_map (s : Supervisor.State) (id : OriginId) (old : ForeignPurpose s) :
    ForeignPurpose {s with flight := s.flight.map (fun flight => {flight with delivery := some id})} := by
  intro flight stored
  cases pending : s.flight with
  | none => simp [pending] at stored
  | some previous =>
    simp [pending] at stored
    subst flight
    exact old previous pending

theorem foreign_delivery (s : Supervisor.State) (id : OriginId) (old : ForeignPurpose s) :
    ForeignPurpose (deliveryCore s id).state := by
  simp only [deliveryCore]
  repeat' first
    | (solve | exact foreign_frame s _ old rfl rfl)
    | (solve | exact foreign_begin s _ _ _ old)
    | split
    | dsimp only
  all_goals exact foreign_invalidate _ (foreign_delivery_map _ id (foreign_begin s _ _ _ old))

theorem foreign_presentation_failure (s : Supervisor.State) (publication : Publication) (old : ForeignPurpose s) :
    ForeignPurpose (presentationFailedCore s publication).state := by
  simp only [presentationFailedCore]
  repeat' first
    | (solve | exact foreign_frame s _ old rfl rfl)
    | (solve | exact foreign_fault s)
    | (solve | exact foreign_begin s _ _ _ old)
    | split
end LakeportSession.Supervisor.Driver
