import LakeportSession.Supervisor.DriverCopyBindingCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation CopySafety

theorem copy_binding_quiet_delta (s next : Supervisor.State) (old : CopyCurrentBinding s)
    (binding : next.binding = s.binding) (delta : CopyDelta s (.typedPlan ByteArray.empty) next) : CopyCurrentBinding next := by
  intro copy stored
  rcases delta copy stored with inherited | fresh
  · exact (old copy inherited).trans binding.symm
  · cases fresh.1

theorem copy_binding_published (s next : Supervisor.State) (actions : List Action)
    (old : CopyCurrentBinding s) (published : publishActions s actions = some next) : CopyCurrentBinding next :=
  copy_binding_frame s next old (publishActions_binding s next actions published) (published_copying s next actions published)

theorem copy_binding_begin (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant)
    (old : CopyCurrentBinding s) : CopyCurrentBinding (beginCall s purpose bytes grant).state := by
  unfold beginCall
  repeat' first | exact copy_binding_frame s _ old rfl rfl | split | dsimp only

theorem copy_binding_accepted (s : Supervisor.State) (reply : Accepted) (old : CopyCurrentBinding s) :
    CopyCurrentBinding (acceptReply s reply).state :=
  copy_binding_quiet_delta s _ old (accepted_binding s reply) (delta_accepted s (.typedPlan ByteArray.empty) reply)

theorem copy_binding_presented (s : Supervisor.State) (token : Token) (commit : PresentationCommitId) (count : Nat) (empty : Bool)
    (old : CopyCurrentBinding s) : CopyCurrentBinding (presentedReply s token commit count empty).state :=
  copy_binding_quiet_delta s _ old (presented_binding s token commit count empty) (delta_presented s (.typedPlan ByteArray.empty) token commit count empty)

theorem copy_binding_completion (s : Supervisor.State) (origin : OriginId) (principal : Nat) (payload : Payload)
    (old : CopyCurrentBinding s) : CopyCurrentBinding (completion s origin principal payload).state :=
  copy_binding_quiet_delta s _ old (completion_binding s origin principal payload) (delta_completion s (.typedPlan ByteArray.empty) origin principal payload)

theorem copy_binding_copied (s : Supervisor.State) (copy : Copy) (old : CopyCurrentBinding s) : CopyCurrentBinding (copied s copy).state := by
  unfold copied
  repeat' first | exact copy_binding_frame s _ old rfl rfl | exact copy_binding_empty _ rfl | split | dsimp only

theorem copy_binding_request (s : Supervisor.State) (origin : OriginId) (old : CopyCurrentBinding s) :
    CopyCurrentBinding (requestCopy s origin).state := by
  unfold requestCopy
  repeat' first | exact copy_binding_frame s _ old rfl rfl | split | dsimp only
  intro copy stored
  simp only [ok,Option.some.injEq] at stored
  subst copy
  rfl
end LakeportSession.Supervisor.Driver
