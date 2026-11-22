import LakeportSession.Supervisor.DriverCopyTargetsHelpers
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety CopySafety

/-- Mathematical supporting invariants, never retained in executable State. -/
structure CopyTargetSupport (s : State) : Prop where
  binding : CopyCurrentBinding s.core
  profiles : ProfileHealthy s
  paused : LocalPausedInv s.core
  exclusive : Calls.Exclusive s.core

theorem copying_call_empty (s : State) (support : CopyTargetSupport s) (copy : Copy)
    (stored : s.core.copying = some copy) : s.core.flight = none := by
  rcases support.exclusive with empty | empty
  · exact empty
  · rw [stored] at empty
    cases empty

theorem copy_authority_origin_absent (s : Supervisor.State) (result : Supervisor.Result)
    (absent : s.copying = none) (origin : CopyEmissionOrigin s result) : CopyAuthorityPlan s result := by
  intro copy stored
  rcases origin copy stored with inherited | emitted
  · rw [absent] at inherited
    cases inherited
  · exact Or.inl ⟨.copyPayload copy,emitted,rfl⟩

theorem copy_authority_plan_begin (s : State) (support : CopyTargetSupport s) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    CopyAuthorityPlan s.core (beginCall s.core purpose bytes grant) := by
  unfold beginCall
  repeat' first
    | exact copy_authority_plan_quiet s _ support.binding support.profiles support.paused rfl rfl rfl
    | split
    | dsimp only

theorem copy_authority_plan_request (s : State) (support : CopyTargetSupport s) (origin : OriginId) :
    CopyAuthorityPlan s.core (requestCopy s.core origin) := by
  unfold requestCopy
  repeat' first
    | exact copy_authority_plan_quiet s _ support.binding support.profiles support.paused rfl rfl rfl
    | (solve | exact copy_authority_plan_issued s.core _ _ rfl (.copyPayload _) List.mem_cons_self rfl)
    | split
    | dsimp only

theorem copy_authority_plan_accepted (s : State) (support : CopyTargetSupport s) (reply : Accepted) :
    CopyAuthorityPlan s.core (acceptReply s.core reply) := by
  cases stored : s.core.copying with
  | none => exact copy_authority_origin_absent s.core _ stored (copy_origin_delta_quiet s.core _ (delta_accepted s.core (.typedPlan ByteArray.empty) reply))
  | some copy =>
    have empty := copying_call_empty s support copy stored
    simp only [acceptReply,matching,empty,Option.any_none,Bool.false_and,Bool.not_false,ite_true]
    exact copy_authority_plan_quiet s _ support.binding support.profiles support.paused rfl rfl rfl

theorem copy_authority_plan_presented (s : State) (support : CopyTargetSupport s) (token : Token) (commit : PresentationCommitId) (count : Nat) (ready : Bool) :
    CopyAuthorityPlan s.core (presentedReply s.core token commit count ready) := by
  cases stored : s.core.copying with
  | none => exact copy_authority_origin_absent s.core _ stored (copy_origin_presented s.core token commit count ready)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    simp only [presentedReply,matching,empty,Option.any_none,Bool.false_and,Bool.not_false,ite_true]
    exact copy_authority_plan_quiet s _ support.binding support.profiles support.paused rfl rfl rfl
end LakeportSession.Supervisor.Driver
