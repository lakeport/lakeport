import LakeportSession.Supervisor.DriverDeliveryJournalFrame
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem pending_delivery_begin (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    PendingDeliveryFrame s (beginCall s purpose bytes grant) :=
  pending_delivery_slot_view s _ (begin_slot_frame s purpose bytes grant).1

theorem pending_delivery_accepted (s : Supervisor.State) (reply : Accepted) : PendingDeliveryFrame s (acceptReply s reply) := by
  rcases accept_reply_pending_frame s reply with stale | empty
  · rw [stale]
    exact pending_delivery_fields s _ rfl rfl rfl
  · exact pending_delivery_empty s _ empty

theorem pending_delivery_presented (s : Supervisor.State) (token : Token) (commit : PresentationCommitId) (count : Nat) (empty : Bool) :
    PendingDeliveryFrame s (presentedReply s token commit count empty) := by
  unfold presentedReply
  repeat' first
    | exact pending_delivery_fields s _ rfl rfl rfl
    | exact pending_delivery_empty s _ rfl
    | exact pending_delivery_fault s
    | split
    | dsimp only

theorem pending_delivery_completion (s : Supervisor.State) (origin : OriginId) (principal : Nat) (payload : Payload) :
    PendingDeliveryFrame s (completion s origin principal payload) := by
  unfold completion
  repeat' first
    | exact pending_delivery_fields s _ rfl rfl rfl
    | (solve | exact published_pending_delivery s _ [.markUnknown origin] _ (by assumption) (by intro action member; simp only [List.mem_singleton] at member; subst action; exact True.intro))
    | (solve | exact published_pending_delivery s _ [.complete origin payload] _ (by assumption) (by intro action member; simp only [List.mem_singleton] at member; subst action; exact True.intro))
    | split
    | dsimp only

theorem pending_delivery_copied (s : Supervisor.State) (copy : Copy) : PendingDeliveryFrame s (copied s copy) := by
  unfold copied
  dsimp only
  split
  · exact pending_delivery_fields s _ rfl rfl rfl
  · split
    · exact pending_delivery_fields s _ rfl rfl rfl
    · apply pending_delivery_fields s _ rfl rfl
      exact delivery_free_step s.broker (.commitBegin copy.origin) True.intro

theorem pending_delivery_copy (s : Supervisor.State) (origin : OriginId) : PendingDeliveryFrame s (requestCopy s origin) :=
  pending_delivery_slot_view s _ (copy_slot_frame s origin).1
end LakeportSession.Supervisor.Driver
