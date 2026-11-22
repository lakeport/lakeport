import LakeportSession.Supervisor.ReservationCapacity
namespace LakeportSession.Supervisor.Reservation
set_option autoImplicit false

def ownerIds (owners : List Owned) : List OriginId := owners.map Owned.origin
def commandAllowance (owners : List Owned) : Nat := (owners.map fun o => o.grant.maxCommandBytes).sum
def completionAllowance (owners : List Owned) : Nat := (owners.map fun o => o.grant.maxCompletionBytes).sum
def lifetimeBytes (owners : List Owned) : Nat := commandAllowance owners + completionAllowance owners

def commandDebt (owners : List Owned) (b : Broker) : Nat :=
  (owners.map fun o => if (lookup b o.origin).isNone then o.grant.maxCommandBytes else 0).sum

def completionDebt (owners : List Owned) (b : Broker) : Nat :=
  (owners.map fun o => if (completionFor b o.origin).isNone then o.grant.maxCompletionBytes else 0).sum

def ByteCredit (owners : List Owned) (b : Broker) : Prop :=
  retainedPayloadBytes b + commandDebt owners b + completionDebt owners b ≤ lifetimeBytes owners

/-- Internal induction machinery: the owner list may include the fresh bounded
batch during preflight. Actual supervisor ownership is proved separately. -/
structure ResourcePlan (owners : List Owned) (b : Broker) : Prop where
  lifecycle : Lifecycle b
  owner_nodup : (ownerIds owners).Nodup
  table_covered : tableIds b ⊆ ownerIds owners
  byte_credit : ByteCredit owners b
  record_budget : 6 * owners.length ≤ b.budget.records
  entry_budget : owners.length ≤ b.budget.entries
  byte_budget : lifetimeBytes owners ≤ b.budget.retainedPayloadBytes

/-- Payload bounds for the two byte-bearing frozen instructions, proved from
actual supervisor reply/ingress checks when lifting this internal predicate. -/
def GrantAdmission (owners : List Owned) : Action → Prop
  | .enroll id p => ∃ o ∈ owners, o.origin = id ∧ payloadBytes p ≤ o.grant.maxCommandBytes
  | .complete id p => ∃ o ∈ owners, o.origin = id ∧ payloadBytes p ≤ o.grant.maxCompletionBytes
  | .releaseRecorded _ | .commitBegin _ | .withdraw _ | .markUnknown _ | .deliveredAppCommit _ _ => True

theorem resource_plan_init (budget : Budget) : ResourcePlan [] (init budget) := by
  exact {
    lifecycle := lifecycle_init budget
    owner_nodup := by simp [ownerIds]
    table_covered := by simp [tableIds,init]
    byte_credit := by simp [ByteCredit,retainedPayloadBytes,commandDebt,completionDebt,lifetimeBytes,commandAllowance,completionAllowance,init]
    record_budget := by simp
    entry_budget := by simp
    byte_budget := by simp [lifetimeBytes,commandAllowance,completionAllowance] }

theorem command_debt_append (left right : List Owned) (b : Broker) :
    commandDebt (left ++ right) b = commandDebt left b + commandDebt right b := by
  simp [commandDebt,List.sum_append]

theorem completion_debt_append (left right : List Owned) (b : Broker) :
    completionDebt (left ++ right) b = completionDebt left b + completionDebt right b := by
  simp [completionDebt,List.sum_append]

theorem lifetime_bytes_append (left right : List Owned) :
    lifetimeBytes (left ++ right) = lifetimeBytes left + lifetimeBytes right := by
  simp only [lifetimeBytes,commandAllowance,completionAllowance,List.map_append,List.sum_append]
  omega

theorem command_debt_le_allowance (owners : List Owned) (b : Broker) : commandDebt owners b ≤ commandAllowance owners := by
  induction owners with
  | nil => simp [commandDebt,commandAllowance]
  | cons o rest ih =>
    simp only [commandDebt,commandAllowance,List.map_cons,List.sum_cons] at ih ⊢
    split <;> omega

theorem completion_debt_le_allowance (owners : List Owned) (b : Broker) : completionDebt owners b ≤ completionAllowance owners := by
  induction owners with
  | nil => simp [completionDebt,completionAllowance]
  | cons o rest ih =>
    simp only [completionDebt,completionAllowance,List.map_cons,List.sum_cons] at ih ⊢
    split <;> omega

theorem byte_credit_extend (owners extra : List Owned) (b : Broker) (h : ByteCredit owners b) :
    ByteCredit (owners ++ extra) b := by
  have command := command_debt_le_allowance extra b
  have completion := completion_debt_le_allowance extra b
  unfold ByteCredit at h ⊢
  rw [command_debt_append,completion_debt_append,lifetime_bytes_append]
  unfold lifetimeBytes
  unfold lifetimeBytes at h
  omega

theorem sum_member_bound (values : List Nat) (value : Nat) (member : value ∈ values) : value ≤ values.sum := by
  induction values with
  | nil => cases member
  | cons x rest ih =>
    rcases List.mem_cons.mp member with rfl | tail
    · simp only [List.sum_cons]; omega
    · have lower := ih tail
      simp only [List.sum_cons]
      omega

theorem command_debt_member (owners : List Owned) (b : Broker) (o : Owned) (member : o ∈ owners)
    (missing : lookup b o.origin = none) : o.grant.maxCommandBytes ≤ commandDebt owners b := by
  apply sum_member_bound
  exact List.mem_map.mpr ⟨o,member,by simp [missing]⟩

theorem completion_debt_member (owners : List Owned) (b : Broker) (o : Owned) (member : o ∈ owners)
    (missing : completionFor b o.origin = none) : o.grant.maxCompletionBytes ≤ completionDebt owners b := by
  apply sum_member_bound
  exact List.mem_map.mpr ⟨o,member,by simp [missing]⟩

theorem table_count_covered (owners : List Owned) (b : Broker) (h : ResourcePlan owners b) :
    b.table.length ≤ owners.length := by
  simpa only [tableIds,ownerIds,List.length_map] using h.lifecycle.table_nodup.length_le_of_subset h.table_covered

theorem record_budget_covered (owners : List Owned) (b : Broker) (h : ResourcePlan owners b) :
    6 * b.table.length ≤ b.budget.records := by
  have covered := table_count_covered owners b h
  have budget := h.record_budget
  omega

theorem fresh_owner_capacity (owners : List Owned) (b : Broker) (o : Owned) (h : ResourcePlan owners b)
    (member : o ∈ owners) (missing : lookup b o.origin = none) :
    6 * (b.table.length + 1) ≤ b.budget.records ∧ b.table.length + 1 ≤ b.budget.entries := by
  have unique := append_nodup (tableIds b) o.origin h.lifecycle.table_nodup (lookup_none_origin_absent b o.origin missing)
  have ownerMember : o.origin ∈ ownerIds owners := List.mem_map.mpr ⟨o,member,rfl⟩
  have subset := append_subset (tableIds b) (ownerIds owners) o.origin h.table_covered ownerMember
  have length := unique.length_le_of_subset subset
  simp only [tableIds,ownerIds,List.length_map,List.length_append,List.length_singleton] at length
  have records := h.record_budget
  have entries := h.entry_budget
  omega

theorem enroll_byte_capacity (owners : List Owned) (b : Broker) (o : Owned) (p : Payload) (h : ResourcePlan owners b)
    (member : o ∈ owners) (missing : lookup b o.origin = none) (bounded : payloadBytes p ≤ o.grant.maxCommandBytes) :
    retainedPayloadBytes b + payloadBytes p ≤ b.budget.retainedPayloadBytes := by
  have debt := command_debt_member owners b o member missing
  have credit := h.byte_credit
  unfold ByteCredit at credit
  have budget := h.byte_budget
  omega

theorem completion_byte_capacity (owners : List Owned) (b : Broker) (o : Owned) (p : Payload) (h : ResourcePlan owners b)
    (member : o ∈ owners) (missing : completionFor b o.origin = none) (bounded : payloadBytes p ≤ o.grant.maxCompletionBytes) :
    retainedPayloadBytes b + payloadBytes p ≤ b.budget.retainedPayloadBytes := by
  have debt := completion_debt_member owners b o member missing
  have credit := h.byte_credit
  unfold ByteCredit at credit
  have budget := h.byte_budget
  omega

/-- Internal plan sufficiency over the actual frozen interpreter. It can still
reject absent, conflicting or wrong-phase instructions; it cannot exhaust a
reserved journal slot or admitted command/completion byte allowance. -/
theorem resource_plan_no_limit (owners : List Owned) (b : Broker) (a : Action)
    (h : ResourcePlan owners b) (admitted : GrantAdmission owners a) :
    (LakeportSession.step b a).error ≠ some LakeportSession.Error.resourceLimit := by
  cases a with
  | enroll id p =>
    rcases admitted with ⟨o,member,eq,bounded⟩
    subst id
    cases found : lookup b o.origin with
    | none =>
      have capacity := fresh_owner_capacity owners b o h member found
      exact enroll_capacity_suffices b o.origin p h.lifecycle capacity.1 capacity.2
        (enroll_byte_capacity owners b o p h member found bounded)
    | some old =>
      simp only [LakeportSession.step,enroll,found]
      split <;> simp [LakeportSession.accept,LakeportSession.reject]
  | releaseRecorded id => exact release_capacity_suffices b id h.lifecycle (record_budget_covered owners b h)
  | commitBegin id => exact handout_capacity_suffices b id h.lifecycle (record_budget_covered owners b h)
  | withdraw id => exact withdraw_capacity_suffices b id h.lifecycle (record_budget_covered owners b h)
  | markUnknown id => exact unknown_capacity_suffices b id h.lifecycle (record_budget_covered owners b h)
  | complete id p =>
    rcases admitted with ⟨o,member,eq,bounded⟩
    subst id
    cases found : completionFor b o.origin with
    | none =>
      exact complete_capacity_suffices b o.origin p h.lifecycle (record_budget_covered owners b h)
        (completion_byte_capacity owners b o p h member found bounded)
    | some old =>
      simp only [LakeportSession.step,complete,found]
      repeat' first | (solve | simp [LakeportSession.accept,LakeportSession.reject]) | split | dsimp only
  | deliveredAppCommit id app => exact deliver_capacity_suffices b id app h.lifecycle (record_budget_covered owners b h)

theorem lookup_enroll_append (b : Broker) (id : OriginId) (p : Payload) (queried : OriginId)
    (fresh : lookup b id = none) :
    lookup {b with table := b.table ++ [⟨id,p⟩]} queried = if queried = id then some p else lookup b queried := by
  unfold lookup at fresh ⊢
  have absent := Option.map_eq_none_iff.mp fresh
  by_cases same : queried = id
  · subst queried
    simp [List.find?_append,absent]
  · cases found : b.table.find? (fun e => e.origin == queried) <;>
      simp [List.find?_append,found,same,Ne.symm same]

theorem completion_append (b : Broker) (id : OriginId) (p : Payload) (queried : OriginId)
    (fresh : completionFor b id = none) :
    completionFor {b with completions := b.completions ++ [⟨id,p⟩]} queried = if queried = id then some p else completionFor b queried := by
  unfold completionFor at fresh ⊢
  have absent := Option.map_eq_none_iff.mp fresh
  by_cases same : queried = id
  · subst queried
    simp [List.find?_append,absent]
  · cases found : b.completions.find? (fun e => e.origin == queried) <;>
      simp [List.find?_append,found,same,Ne.symm same]

/-- A proof helper over finite lists, not a function retained in protocol state. -/
theorem sum_remove_unique (owners : List Owned) (o : Owned) (weight : Owned → Nat)
    (unique : (ownerIds owners).Nodup) (member : o ∈ owners) :
    (owners.map (fun x => if x.origin = o.origin then 0 else weight x)).sum + weight o = (owners.map weight).sum := by
  induction owners with
  | nil => cases member
  | cons head rest ih =>
    have parts : head.origin ∉ ownerIds rest ∧ (ownerIds rest).Nodup := by
      simpa only [ownerIds,List.map_cons,List.nodup_cons] using unique
    rcases List.mem_cons.mp member with same | tail
    · subst o
      have restEq : rest.map (fun x => if x.origin = head.origin then 0 else weight x) = rest.map weight := by
        apply List.map_congr_left
        intro x hx
        have different : x.origin ≠ head.origin := by
          intro eq
          exact parts.1 (List.mem_map.mpr ⟨x,hx,eq⟩)
        simp only [different,ite_false]
      simp only [List.map_cons,List.sum_cons,ite_true,restEq]
      omega
    · have different : head.origin ≠ o.origin := by
        intro eq
        exact parts.1 (List.mem_map.mpr ⟨o,tail,eq.symm⟩)
      have reduced := ih parts.2 tail
      simp only [List.map_cons,List.sum_cons,different,ite_false]
      omega

theorem command_debt_enroll_append (owners : List Owned) (b : Broker) (o : Owned) (p : Payload)
    (unique : (ownerIds owners).Nodup) (member : o ∈ owners) (missing : lookup b o.origin = none) :
    commandDebt owners {b with table := b.table ++ [⟨o.origin,p⟩]} + o.grant.maxCommandBytes = commandDebt owners b := by
  have changed : commandDebt owners {b with table := b.table ++ [⟨o.origin,p⟩]} =
      (owners.map fun x => if x.origin = o.origin then 0 else if (lookup b x.origin).isNone then x.grant.maxCommandBytes else 0).sum := by
    unfold commandDebt
    apply congrArg List.sum
    apply List.map_congr_left
    intro x _
    rw [lookup_enroll_append b o.origin p x.origin missing]
    split <;> simp_all
  have removed := sum_remove_unique owners o
    (fun x => if (lookup b x.origin).isNone then x.grant.maxCommandBytes else 0) unique member
  rw [← changed] at removed
  simpa [commandDebt,missing] using removed

theorem completion_debt_complete_append (owners : List Owned) (b : Broker) (o : Owned) (p : Payload)
    (unique : (ownerIds owners).Nodup) (member : o ∈ owners) (missing : completionFor b o.origin = none) :
    completionDebt owners {b with completions := b.completions ++ [⟨o.origin,p⟩]} + o.grant.maxCompletionBytes = completionDebt owners b := by
  have changed : completionDebt owners {b with completions := b.completions ++ [⟨o.origin,p⟩]} =
      (owners.map fun x => if x.origin = o.origin then 0 else if (completionFor b x.origin).isNone then x.grant.maxCompletionBytes else 0).sum := by
    unfold completionDebt
    apply congrArg List.sum
    apply List.map_congr_left
    intro x _
    rw [completion_append b o.origin p x.origin missing]
    split <;> simp_all
  have removed := sum_remove_unique owners o
    (fun x => if (completionFor b x.origin).isNone then x.grant.maxCompletionBytes else 0) unique member
  rw [← changed] at removed
  simpa [completionDebt,missing] using removed

theorem retained_enroll_append (b : Broker) (id : OriginId) (p : Payload) :
    retainedPayloadBytes {b with table := b.table ++ [⟨id,p⟩]} = retainedPayloadBytes b + payloadBytes p := by
  simp only [retainedPayloadBytes,List.map_append,List.map_cons,List.map_nil,List.sum_append,List.sum_cons,List.sum_nil]
  omega

theorem retained_completion_append (b : Broker) (id : OriginId) (p : Payload) :
    retainedPayloadBytes {b with completions := b.completions ++ [⟨id,p⟩]} = retainedPayloadBytes b + payloadBytes p := by
  simp only [retainedPayloadBytes,List.map_append,List.map_cons,List.map_nil,List.sum_append,List.sum_cons,List.sum_nil]
  omega

theorem byte_credit_enroll_append (owners : List Owned) (b : Broker) (o : Owned) (p : Payload)
    (credit : ByteCredit owners b) (unique : (ownerIds owners).Nodup) (member : o ∈ owners)
    (missing : lookup b o.origin = none) (bounded : payloadBytes p ≤ o.grant.maxCommandBytes) :
    ByteCredit owners {b with table := b.table ++ [⟨o.origin,p⟩]} := by
  have replacement := command_debt_enroll_append owners b o p unique member missing
  unfold ByteCredit at credit ⊢
  rw [retained_enroll_append]
  change retainedPayloadBytes b + payloadBytes p + commandDebt owners {b with table := b.table ++ [⟨o.origin,p⟩]} + completionDebt owners b ≤ lifetimeBytes owners
  omega

theorem byte_credit_completion_append (owners : List Owned) (b : Broker) (o : Owned) (p : Payload)
    (credit : ByteCredit owners b) (unique : (ownerIds owners).Nodup) (member : o ∈ owners)
    (missing : completionFor b o.origin = none) (bounded : payloadBytes p ≤ o.grant.maxCompletionBytes) :
    ByteCredit owners {b with completions := b.completions ++ [⟨o.origin,p⟩]} := by
  have replacement := completion_debt_complete_append owners b o p unique member missing
  unfold ByteCredit at credit ⊢
  rw [retained_completion_append]
  change retainedPayloadBytes b + payloadBytes p + commandDebt owners b + completionDebt owners {b with completions := b.completions ++ [⟨o.origin,p⟩]} ≤ lifetimeBytes owners
  omega

theorem resource_plan_storage_frame (owners : List Owned) (b next : Broker) (h : ResourcePlan owners b)
    (life : Lifecycle next) (table : next.table = b.table) (completed : next.completions = b.completions)
    (budget : next.budget = b.budget) : ResourcePlan owners next := by
  exact {
    lifecycle := life
    owner_nodup := h.owner_nodup
    table_covered := by simpa only [tableIds,table] using h.table_covered
    byte_credit := by simpa [ByteCredit,retainedPayloadBytes,commandDebt,completionDebt,lookup,completionFor,table,completed] using h.byte_credit
    record_budget := by simpa only [budget] using h.record_budget
    entry_budget := by simpa only [budget] using h.entry_budget
    byte_budget := by simpa only [budget] using h.byte_budget }

def NoPayloadChange : Action → Prop
  | .enroll _ _ | .complete _ _ => False
  | .releaseRecorded _ | .commitBegin _ | .withdraw _ | .markUnknown _ | .deliveredAppCommit _ _ => True

theorem non_payload_storage (b : Broker) (a : Action) (stable : NoPayloadChange a) :
    (LakeportSession.step b a).state.table = b.table ∧
    (LakeportSession.step b a).state.completions = b.completions ∧
    (LakeportSession.step b a).state.budget = b.budget := by
  cases a with
  | enroll _ _ => cases stable
  | complete _ _ => cases stable
  | releaseRecorded id =>
    simp only [LakeportSession.step,releaseRecorded]
    repeat' first | (solve | exact ⟨rfl,rfl,rfl⟩) | split | dsimp only
  | commitBegin id =>
    simp only [LakeportSession.step,commitBegin]
    repeat' first | (solve | exact ⟨rfl,rfl,rfl⟩) | split | dsimp only
  | withdraw id =>
    simp only [LakeportSession.step,withdraw]
    repeat' first | (solve | exact ⟨rfl,rfl,rfl⟩) | split | dsimp only
  | markUnknown id =>
    simp only [LakeportSession.step,markUnknown]
    repeat' first | (solve | exact ⟨rfl,rfl,rfl⟩) | split | dsimp only
  | deliveredAppCommit id app =>
    simp only [LakeportSession.step,deliveredAppCommit]
    repeat' first | (solve | exact ⟨rfl,rfl,rfl⟩) | split | dsimp only

theorem resource_plan_non_payload (owners : List Owned) (b : Broker) (a : Action)
    (h : ResourcePlan owners b) (stable : NoPayloadChange a) : ResourcePlan owners (LakeportSession.step b a).state := by
  have stored := non_payload_storage b a stable
  exact resource_plan_storage_frame owners b _ h (lifecycle_step b a h.lifecycle) stored.1 stored.2.1 stored.2.2

theorem resource_plan_enroll_append (owners : List Owned) (b : Broker) (o : Owned) (p : Payload)
    (h : ResourcePlan owners b) (member : o ∈ owners) (fresh : lookup b o.origin = none)
    (bounded : payloadBytes p ≤ o.grant.maxCommandBytes) : ResourcePlan owners {b with table := b.table ++ [⟨o.origin,p⟩]} := by
  have ownerMember : o.origin ∈ ownerIds owners := List.mem_map.mpr ⟨o,member,rfl⟩
  exact {
    lifecycle := lifecycle_enroll_append b o.origin p h.lifecycle (lookup_none_origin_absent b o.origin fresh)
    owner_nodup := h.owner_nodup
    table_covered := by simpa only [tableIds,List.map_append,List.map_cons,List.map_nil] using append_subset (tableIds b) (ownerIds owners) o.origin h.table_covered ownerMember
    byte_credit := byte_credit_enroll_append owners b o p h.byte_credit h.owner_nodup member fresh bounded
    record_budget := h.record_budget
    entry_budget := h.entry_budget
    byte_budget := h.byte_budget }

theorem resource_plan_complete_append (owners : List Owned) (b : Broker) (o : Owned) (p : Payload)
    (h : ResourcePlan owners b) (member : o ∈ owners) (handed : o.origin ∈ b.handedOut)
    (fresh : completionFor b o.origin = none) (bounded : payloadBytes p ≤ o.grant.maxCompletionBytes) :
    ResourcePlan owners {b with completions := b.completions ++ [⟨o.origin,p⟩]} := by
  exact {
    lifecycle := lifecycle_complete_append b o.origin p h.lifecycle handed (completion_none_absent b o.origin fresh)
    owner_nodup := h.owner_nodup
    table_covered := h.table_covered
    byte_credit := byte_credit_completion_append owners b o p h.byte_credit h.owner_nodup member fresh bounded
    record_budget := h.record_budget
    entry_budget := h.entry_budget
    byte_budget := h.byte_budget }

theorem resource_plan_step (owners : List Owned) (b : Broker) (a : Action)
    (h : ResourcePlan owners b) (admitted : GrantAdmission owners a) : ResourcePlan owners (LakeportSession.step b a).state := by
  cases a with
  | enroll id p =>
    rcases admitted with ⟨o,member,eq,bounded⟩
    subst id
    simp only [LakeportSession.step,enroll]
    repeat' first
      | (solve | exact h)
      | (solve | exact resource_plan_enroll_append owners b o p h member (by assumption) bounded)
      | split
      | dsimp only
  | complete id p =>
    rcases admitted with ⟨o,member,eq,bounded⟩
    subst id
    simp only [LakeportSession.step,complete]
    repeat' first
      | (solve | exact h)
      | (solve | exact resource_plan_complete_append owners b o p h member (by simp_all) (by assumption) bounded)
      | split
      | dsimp only
  | releaseRecorded id => exact resource_plan_non_payload owners b (.releaseRecorded id) h trivial
  | commitBegin id => exact resource_plan_non_payload owners b (.commitBegin id) h trivial
  | withdraw id => exact resource_plan_non_payload owners b (.withdraw id) h trivial
  | markUnknown id => exact resource_plan_non_payload owners b (.markUnknown id) h trivial
  | deliveredAppCommit id app => exact resource_plan_non_payload owners b (.deliveredAppCommit id app) h trivial

theorem resource_plan_run (owners : List Owned) (b : Broker) (actions : List Action)
    (h : ResourcePlan owners b) (admitted : ∀ a ∈ actions, GrantAdmission owners a) :
    ResourcePlan owners (LakeportSession.run b actions) := by
  induction actions generalizing b with
  | nil => exact h
  | cons a rest ih =>
    exact ih _ (resource_plan_step owners b a h (admitted a (List.mem_cons_self)))
      (fun action member => admitted action (List.mem_cons_of_mem a member))

def NoResourceTrace (b : Broker) : List Action → Prop
  | [] => True
  | a :: rest => (LakeportSession.step b a).error ≠ some LakeportSession.Error.resourceLimit ∧
      NoResourceTrace (LakeportSession.step b a).state rest

theorem resource_plan_trace_no_limit (owners : List Owned) (b : Broker) (actions : List Action)
    (h : ResourcePlan owners b) (admitted : ∀ a ∈ actions, GrantAdmission owners a) : NoResourceTrace b actions := by
  induction actions generalizing b with
  | nil => trivial
  | cons a rest ih =>
    have head := admitted a (List.mem_cons_self)
    exact ⟨resource_plan_no_limit owners b a h head,
      ih _ (resource_plan_step owners b a h head) (fun action member => admitted action (List.mem_cons_of_mem a member))⟩

end LakeportSession.Supervisor.Reservation
