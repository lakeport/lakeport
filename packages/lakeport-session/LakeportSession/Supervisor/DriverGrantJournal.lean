import LakeportSession.Supervisor.DriverGrantSeal
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety

theorem certificate_journal_metadata (s next : Supervisor.State) (actions : List Action)
    (old : GrantCertificate s) (registered : ownerIds s.owned ⊆ tableIds s.broker)
    (owners : next.owned = s.owned) (journal : next.broker = LakeportSession.run s.broker actions)
    (orphans : next.dispositions = s.dispositions) (grants : next.grants = s.grants)
    (reload : next.reload = s.reload) (phase : paused next = paused s) : GrantCertificate next := by
  apply certificate_after_actions s next actions old registered owners journal
  · rw [orphans]; exact fun _ member => member
  · exact retained_grants_frame s next grants reload phase

theorem certificate_published_image (s produced following : Supervisor.State) (actions : List Action)
    (published : publishActions s actions = some produced) (old : GrantCertificate s)
    (registered : ownerIds s.owned ⊆ tableIds s.broker)
    (owners : following.owned = produced.owned) (broker : following.broker = produced.broker)
    (orphans : following.dispositions = produced.dispositions) (grants : following.grants = produced.grants)
    (reload : following.reload = produced.reload) (phase : paused following = paused produced) :
    GrantCertificate following := by
  obtain ⟨b,accepted,rfl⟩ := published_state s produced actions published
  exact certificate_journal_metadata s following actions old registered owners
    (broker.trans (batch_embedding s.broker actions b accepted).symm) orphans grants reload phase

theorem completion_grant_certificate (s : Supervisor.State) (id : OriginId) (principal : Nat) (payload : Payload)
    (old : GrantCertificate s) (registered : ownerIds s.owned ⊆ tableIds s.broker) :
    GrantCertificate (completion s id principal payload).state := by
  unfold completion
  repeat' first | exact old | split | dsimp only
  all_goals
    rename_i produced published
    refine certificate_published_image s produced _ _ published old registered ?_ ?_ ?_ ?_ ?_ ?_
    all_goals rfl

theorem presented_grant_certificate (s : Supervisor.State) (token : Token) (commit : PresentationCommitId)
    (count : Nat) (ready : Bool) (old : GrantCertificate s)
    (registered : ownerIds s.owned ⊆ tableIds s.broker) :
    GrantCertificate (presentedReply s token commit count ready).state := by
  unfold presentedReply
  repeat' first | exact old | exact fault_grant_certificate s old registered | split | dsimp only
  all_goals
    rename_i produced published
    refine certificate_published_image s produced _ _ published old registered ?_ ?_ ?_ ?_ ?_ ?_
    all_goals rfl

theorem request_copy_grant_certificate (s : Supervisor.State) (id : OriginId) (old : GrantCertificate s) :
    GrantCertificate (requestCopy s id).state := by
  unfold requestCopy
  repeat' first
    | (solve | exact certificate_frame s _ old rfl rfl rfl (retained_grants_frame s _ rfl rfl rfl))
    | split
    | dsimp only

theorem copied_grant_certificate (s : Supervisor.State) (copy : Copy) (old : GrantCertificate s)
    (registered : ownerIds s.owned ⊆ tableIds s.broker) : GrantCertificate (copied s copy).state := by
  unfold copied
  repeat' first | exact old | split | dsimp only
  refine certificate_journal_metadata s _ [.commitBegin copy.origin] old registered ?_ ?_ ?_ ?_ ?_ ?_
  all_goals rfl
end LakeportSession.Supervisor.Driver
