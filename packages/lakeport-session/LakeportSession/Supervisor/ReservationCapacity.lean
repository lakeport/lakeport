import LakeportSession.Supervisor.BrokerLifecycle
namespace LakeportSession.Supervisor.Reservation
set_option autoImplicit false

theorem release_slot (b : Broker) (id : OriginId) (h : Lifecycle b)
    (known : lookup b id ≠ none) (missing : id ∉ b.released) : recordCount b + 1 ≤ 6 * b.table.length :=
  record_count_missing_slot b h b.released (by simp [channels]) id (lookup_present_table b id known) missing

theorem handout_slot (b : Broker) (id : OriginId) (h : Lifecycle b)
    (released : id ∈ b.released) (notHanded : id ∉ b.handedOut) (notWithdrawn : id ∉ b.withdrawn) :
    recordCount b + 1 ≤ 6 * b.table.length := by
  apply record_count_missing_slot b h (b.handedOut ++ b.withdrawn) (by simp [channels]) id (h.released_table released)
  intro member
  rcases List.mem_append.mp member with handed | withdrawn
  · exact notHanded handed
  · exact notWithdrawn withdrawn

theorem withdraw_slot (b : Broker) (id : OriginId) (h : Lifecycle b)
    (known : lookup b id ≠ none) (notHanded : id ∉ b.handedOut) (notWithdrawn : id ∉ b.withdrawn) :
    recordCount b + 1 ≤ 6 * b.table.length := by
  apply record_count_missing_slot b h (b.handedOut ++ b.withdrawn) (by simp [channels]) id (lookup_present_table b id known)
  intro member
  rcases List.mem_append.mp member with handed | withdrawn
  · exact notHanded handed
  · exact notWithdrawn withdrawn

theorem unknown_slot (b : Broker) (id : OriginId) (h : Lifecycle b)
    (handed : id ∈ b.handedOut) (missing : id ∉ b.unknown) : recordCount b + 1 ≤ 6 * b.table.length :=
  record_count_missing_slot b h b.unknown (by simp [channels]) id (handed_table b h handed) missing

theorem complete_slot (b : Broker) (id : OriginId) (h : Lifecycle b)
    (handed : id ∈ b.handedOut) (missing : completionFor b id = none) : recordCount b + 1 ≤ 6 * b.table.length :=
  record_count_missing_slot b h (completionIds b) (by simp [channels]) id (handed_table b h handed) (completion_none_absent b id missing)

theorem deliver_slot (b : Broker) (id : OriginId) (h : Lifecycle b)
    (completed : completionFor b id ≠ none) (missing : b.deliveries.find? (fun d => d.origin == id) = none) :
    recordCount b + 1 ≤ 6 * b.table.length :=
  record_count_missing_slot b h (deliveryIds b) (by simp [channels]) id
    (completion_table b h (completion_present_member b id completed)) (delivery_none_absent b id missing)

/-- These local sufficiency lemmas expose their capacity premises. The supervisor
reservation invariant must derive those premises before an availability claim. -/
theorem enroll_capacity_suffices (b : Broker) (id : OriginId) (p : Payload) (h : Lifecycle b)
    (records : 6 * (b.table.length + 1) ≤ b.budget.records)
    (entries : b.table.length + 1 ≤ b.budget.entries)
    (bytes : retainedPayloadBytes b + payloadBytes p ≤ b.budget.retainedPayloadBytes) :
    (enroll b id p).error ≠ some LakeportSession.Error.resourceLimit := by
  have count := record_count_bound b h
  have slot : recordCount b + 1 ≤ b.budget.records := by omega
  unfold enroll
  repeat' first | (solve | simp [LakeportSession.accept,LakeportSession.reject]) | split | dsimp only
  all_goals simp_all [room]

theorem release_capacity_suffices (b : Broker) (id : OriginId) (h : Lifecycle b)
    (records : 6 * b.table.length ≤ b.budget.records) :
    (releaseRecorded b id).error ≠ some LakeportSession.Error.resourceLimit := by
  unfold releaseRecorded
  repeat' first | (solve | simp [LakeportSession.accept,LakeportSession.reject]) | split | dsimp only
  all_goals
    have slot := release_slot b id h (by simp_all) (by simp_all)
    have roomBound := Nat.le_trans slot records
    simp_all [room]

theorem handout_capacity_suffices (b : Broker) (id : OriginId) (h : Lifecycle b)
    (records : 6 * b.table.length ≤ b.budget.records) :
    (commitBegin b id).error ≠ some LakeportSession.Error.resourceLimit := by
  unfold commitBegin
  repeat' first | (solve | simp [LakeportSession.reject]) | split | dsimp only
  all_goals
    have slot := handout_slot b id h (by simp_all [eligible]) (by simp_all [eligible]) (by simp_all [eligible])
    have roomBound := Nat.le_trans slot records
    simp_all [room]

theorem withdraw_capacity_suffices (b : Broker) (id : OriginId) (h : Lifecycle b)
    (records : 6 * b.table.length ≤ b.budget.records) :
    (withdraw b id).error ≠ some LakeportSession.Error.resourceLimit := by
  unfold withdraw
  repeat' first | (solve | simp [LakeportSession.accept,LakeportSession.reject]) | split | dsimp only
  all_goals
    have slot := withdraw_slot b id h (by simp_all) (by simp_all) (by simp_all)
    have roomBound := Nat.le_trans slot records
    simp_all [room]

theorem unknown_capacity_suffices (b : Broker) (id : OriginId) (h : Lifecycle b)
    (records : 6 * b.table.length ≤ b.budget.records) :
    (markUnknown b id).error ≠ some LakeportSession.Error.resourceLimit := by
  unfold markUnknown
  repeat' first | (solve | simp [LakeportSession.accept,LakeportSession.reject]) | split | dsimp only
  all_goals
    have slot := unknown_slot b id h (by simp_all) (by simp_all)
    have roomBound := Nat.le_trans slot records
    simp_all [room]

theorem complete_capacity_suffices (b : Broker) (id : OriginId) (p : Payload) (h : Lifecycle b)
    (records : 6 * b.table.length ≤ b.budget.records)
    (bytes : retainedPayloadBytes b + payloadBytes p ≤ b.budget.retainedPayloadBytes) :
    (complete b id p).error ≠ some LakeportSession.Error.resourceLimit := by
  unfold complete
  repeat' first | (solve | simp [LakeportSession.accept,LakeportSession.reject]) | split | dsimp only
  all_goals
    have slot := complete_slot b id h (by simp_all) (by assumption)
    have roomBound := Nat.le_trans slot records
    simp_all [room]

theorem deliver_capacity_suffices (b : Broker) (id : OriginId) (app : AppCommitId) (h : Lifecycle b)
    (records : 6 * b.table.length ≤ b.budget.records) :
    (deliveredAppCommit b id app).error ≠ some LakeportSession.Error.resourceLimit := by
  unfold deliveredAppCommit
  repeat' first | (solve | simp [LakeportSession.accept,LakeportSession.reject]) | split | dsimp only
  all_goals
    have slot := deliver_slot b id h (by simp_all) (by assumption)
    have roomBound := Nat.le_trans slot records
    simp_all [room]

end LakeportSession.Supervisor.Reservation
