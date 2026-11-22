import LakeportSession.Supervisor.DriverCopyTargetsPrepare
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem copy_authority_plan_offer_core (s : State) (support : CopyTargetSupport s) (candidate : Candidate) :
    CopyAuthorityPlan s.core (offerCore s.core candidate) := by
  cases stored : s.core.copying with
  | none => exact copy_authority_origin_absent s.core _ stored (copy_origin_offer_core s.core candidate)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    have blocked : idle s.core = false := by simp [idle,stored]
    simp only [offerCore,unpaused,blocked,Bool.not_false,ite_true]
    repeat' first
      | exact copy_authority_plan_quiet s _ support.binding support.profiles support.paused rfl rfl rfl
      | exact copy_authority_plan_empty s.core _ rfl
      | exact copy_authority_plan_fault s.core
      | split
      | dsimp only

theorem copy_authority_plan_cut_core (s : State) (support : CopyTargetSupport s)  :
    CopyAuthorityPlan s.core (cutCore s.core) := by
  cases stored : s.core.copying with
  | none => exact copy_authority_origin_absent s.core _ stored (copy_origin_cut_core s.core)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    have blocked : idle s.core = false := by simp [idle,stored]
    simp only [cutCore,blocked,Bool.not_false,Bool.true_or,Bool.or_true,ite_true]
    repeat' first
      | exact copy_authority_plan_quiet s _ support.binding support.profiles support.paused rfl rfl rfl
      | exact copy_authority_plan_empty s.core _ rfl
      | exact copy_authority_plan_fault s.core
      | split
      | dsimp only

theorem copy_authority_plan_checkpoint_core (s : State) (support : CopyTargetSupport s) (token : Token) (checkpoint : Checkpoint) :
    CopyAuthorityPlan s.core (checkpointCore s.core token checkpoint) := by
  cases stored : s.core.copying with
  | none => exact copy_authority_origin_absent s.core _ stored (copy_origin_checkpoint_core s.core token checkpoint)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    have blocked : idle s.core = false := by simp [idle,stored]
    simp only [checkpointCore,matching,empty,Option.any_none,Bool.false_and,Bool.not_false,Bool.true_or,ite_true]
    repeat' first
      | exact copy_authority_plan_quiet s _ support.binding support.profiles support.paused rfl rfl rfl
      | exact copy_authority_plan_empty s.core _ rfl
      | exact copy_authority_plan_fault s.core
      | split
      | dsimp only

theorem copy_authority_plan_ack_core (s : State) (support : CopyTargetSupport s) (pub : Publication) :
    CopyAuthorityPlan s.core (ackCore s.core pub) := by
  cases stored : s.core.copying with
  | none => exact copy_authority_origin_absent s.core _ stored (copy_origin_ack_core s.core pub)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    have blocked : idle s.core = false := by simp [idle,stored]
    simp only [ackCore,beginCall,empty,unpaused,busy,Bool.true_or,Bool.or_true,ite_true]
    repeat' first
      | exact copy_authority_plan_quiet s _ support.binding support.profiles support.paused rfl rfl rfl
      | exact copy_authority_plan_empty s.core _ rfl
      | exact copy_authority_plan_fault s.core
      | split
      | dsimp only

theorem copy_authority_plan_accept_core (s : State) (support : CopyTargetSupport s) (reply : Accepted) :
    CopyAuthorityPlan s.core (acceptCore s.core reply) := by
  cases stored : s.core.copying with
  | none => exact copy_authority_origin_absent s.core _ stored (copy_origin_accept_core s.core reply)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    have blocked : idle s.core = false := by simp [idle,stored]
    simp only [acceptCore,precandidatePending,acceptReply,matching,empty,Option.any_none,unpaused,Bool.false_and,Bool.not_false,ite_true]
    repeat' first
      | exact copy_authority_plan_quiet s _ support.binding support.profiles support.paused rfl rfl rfl
      | exact copy_authority_plan_empty s.core _ rfl
      | exact copy_authority_plan_fault s.core
      | split
      | dsimp only
    all_goals cases retained : s.core.reload <;> simp_all

theorem copy_authority_plan_presentation_failure_core (s : State) (support : CopyTargetSupport s) (pub : Publication) :
    CopyAuthorityPlan s.core (presentationFailedCore s.core pub) := by
  cases stored : s.core.copying with
  | none => exact copy_authority_origin_absent s.core _ stored (copy_origin_presentation_failure_core s.core pub)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    have blocked : idle s.core = false := by simp [idle,stored]
    simp only [presentationFailedCore,beginCall,empty,unpaused,busy,Bool.true_or,Bool.or_true,ite_true]
    repeat' first
      | exact copy_authority_plan_quiet s _ support.binding support.profiles support.paused rfl rfl rfl
      | exact copy_authority_plan_empty s.core _ rfl
      | exact copy_authority_plan_fault s.core
      | split
      | dsimp only

theorem copy_authority_plan_delivery_core (s : State) (support : CopyTargetSupport s) (origin : OriginId) :
    CopyAuthorityPlan s.core (deliveryCore s.core origin) := by
  cases stored : s.core.copying with
  | none => exact copy_authority_origin_absent s.core _ stored (copy_origin_delivery_core s.core origin)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    have blocked : idle s.core = false := by simp [idle,stored]
    simp only [deliveryCore,beginCall,empty,unpaused,busy,Bool.true_or,Bool.or_true,ite_true]
    repeat' first
      | exact copy_authority_plan_quiet s _ support.binding support.profiles support.paused rfl rfl rfl
      | exact copy_authority_plan_empty s.core _ rfl
      | exact copy_authority_plan_fault s.core
      | split
      | dsimp only
end LakeportSession.Supervisor.Driver
