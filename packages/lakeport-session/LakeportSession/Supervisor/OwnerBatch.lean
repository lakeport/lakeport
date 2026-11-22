import LakeportSession.Supervisor.BrokerCredits
import LakeportSession.Supervisor.JournalEmbedding
namespace LakeportSession.Supervisor.Reservation
set_option autoImplicit false

def batchOwners (s : State) (presentation : PresentationCommitId) (commands : List Command) : List Owned :=
  ((origins s presentation commands).zip commands).map fun (id,c) => ⟨id,c.grant⟩

def batchActions (s : State) (presentation : PresentationCommitId) (commands : List Command) : List Action :=
  ((origins s presentation commands).zip commands).map fun (id,c) => .enroll id c.payload

theorem table_member_lookup (b : Broker) (id : OriginId) (member : id ∈ tableIds b) : ∃ p, lookup b id = some p := by
  cases found : lookup b id with
  | none => exact False.elim (lookup_none_origin_absent b id found member)
  | some p => exact ⟨p,rfl⟩

theorem table_run_monotone (b : Broker) (actions : List Action) : tableIds b ⊆ tableIds (LakeportSession.run b actions) := by
  intro id member
  rcases table_member_lookup b id member with ⟨p,known⟩
  exact lookup_some_table _ id p (immutable_payload_trace b actions id p known)

theorem enroll_accepted_lookup (b : Broker) (id : OriginId) (p : Payload) (accepted : (enroll b id p).error = none) :
    lookup (enroll b id p).state id = some p := by
  cases found : lookup b id with
  | none =>
    simp only [enroll,found] at accepted ⊢
    split at accepted
    · rename_i roomChecked
      simp only [ite_eq_left roomChecked,LakeportSession.accept]
      simpa using lookup_enroll_append b id p id found
    · simp [LakeportSession.reject] at accepted
  | some old =>
    simp only [enroll,found] at accepted ⊢
    split at accepted
    · rename_i same
      simp only [ite_eq_left same,LakeportSession.accept]
      simpa only [same] using found
    · simp [LakeportSession.reject] at accepted

def AcceptedTrace (b : Broker) : List Action → Prop
  | [] => True
  | a :: rest => (LakeportSession.step b a).error = none ∧ AcceptedTrace (LakeportSession.step b a).state rest

theorem batch_accepted_trace (b : Broker) (actions : List Action) (next : Broker)
    (accepted : batch b actions = some next) : AcceptedTrace b actions := by
  induction actions generalizing b with
  | nil => trivial
  | cons a rest ih =>
    simp only [batch] at accepted
    split at accepted
    · contradiction
    · constructor
      · cases error : (LakeportSession.step b a).error with
        | none => rfl
        | some reason => simp_all
      · exact ih _ accepted

theorem accepted_trace_enroll (b : Broker) (actions : List Action) (id : OriginId) (p : Payload)
    (accepted : AcceptedTrace b actions) (member : Action.enroll id p ∈ actions) :
    lookup (LakeportSession.run b actions) id = some p := by
  induction actions generalizing b with
  | nil => cases member
  | cons a rest ih =>
    rcases List.mem_cons.mp member with same | tail
    · subst a
      exact immutable_payload_trace _ rest id p (enroll_accepted_lookup b id p accepted.1)
    · exact ih _ accepted.2 tail

theorem batch_enroll_known (b : Broker) (actions : List Action) (next : Broker)
    (accepted : batch b actions = some next) (id : OriginId) (p : Payload)
    (member : Action.enroll id p ∈ actions) : lookup next id = some p := by
  rw [← batch_embedding b actions next accepted]
  exact accepted_trace_enroll b actions id p (batch_accepted_trace b actions next accepted) member

theorem origins_length (s : State) (presentation : PresentationCommitId) (commands : List Command) :
    (origins s presentation commands).length = commands.length := by simp [origins]

theorem origins_indices (s : State) (presentation : PresentationCommitId) (commands : List Command) :
    (origins s presentation commands).map OriginId.index = List.range' 0 commands.length := by
  simpa only [origins,List.map_map,Function.comp_def] using List.zipIdx_map_snd 0 commands

theorem origins_nodup (s : State) (presentation : PresentationCommitId) (commands : List Command) :
    (origins s presentation commands).Nodup := by
  have indices : ((origins s presentation commands).map OriginId.index).Nodup := by
    rw [origins_indices]
    exact List.nodup_range'
  exact List.Pairwise.of_map OriginId.index (fun a b different same => different (congrArg OriginId.index same)) indices

theorem batch_owner_ids (s : State) (presentation : PresentationCommitId) (commands : List Command) :
    ownerIds (batchOwners s presentation commands) = origins s presentation commands := by
  simp only [ownerIds,batchOwners,List.map_map]
  change ((origins s presentation commands).zip commands).map Prod.fst = origins s presentation commands
  exact List.map_fst_zip (by simp [origins])

theorem batch_owners_length (s : State) (presentation : PresentationCommitId) (commands : List Command) :
    (batchOwners s presentation commands).length = commands.length := by simp [batchOwners,origins]

theorem published_batch (s next : State) (actions : List Action) (h : publishActions s actions = some next) :
    batch s.broker actions = some next.broker := by
  unfold publishActions at h
  cases found : batch s.broker actions with
  | none => simp [found] at h
  | some b => simp [found] at h; subst next; rfl

theorem published_state (s next : State) (actions : List Action) (h : publishActions s actions = some next) :
    ∃ b, batch s.broker actions = some b ∧ next = {s with broker := b} := by
  unfold publishActions at h
  cases found : batch s.broker actions with
  | none => simp [found] at h
  | some b => simp [found] at h; exact ⟨b,rfl,h.symm⟩

theorem batch_owners_registered (s : State) (presentation : PresentationCommitId) (commands : List Command)
    (suffix : List Action) (next : Broker) (accepted : batch s.broker (batchActions s presentation commands ++ suffix) = some next)
    (oldRegistered : ownerIds s.owned ⊆ tableIds s.broker) :
    ownerIds (s.owned ++ batchOwners s presentation commands) ⊆ tableIds next := by
  intro id member
  simp only [ownerIds,List.map_append,List.mem_append] at member
  rcases member with old | new
  · have retained := table_run_monotone s.broker (batchActions s presentation commands ++ suffix) (oldRegistered old)
    rw [batch_embedding s.broker _ next accepted] at retained
    exact retained
  · rcases List.mem_map.mp new with ⟨o,member,same⟩
    rcases List.mem_map.mp member with ⟨⟨origin,c⟩,pair,rfl⟩
    change origin = id at same
    subst id
    have instruction : Action.enroll origin c.payload ∈ batchActions s presentation commands :=
      List.mem_map.mpr ⟨(origin,c),pair,rfl⟩
    have known := batch_enroll_known s.broker _ next accepted origin c.payload (List.mem_append_left suffix instruction)
    exact lookup_some_table next origin c.payload known

theorem checked_commands (s : State) (f : Flight) (commands : List Command)
    (checked : commandsOK s f commands = true) :
    commands.length ≤ f.grant.maxCommands ∧
      ∀ c ∈ commands, c.grant = f.grant ∧ payloadBytes c.payload ≤ c.grant.maxCommandBytes := by
  simp only [commandsOK,Bool.and_eq_true,List.all_eq_true] at checked
  refine ⟨of_decide_eq_true checked.1,?_⟩
  intro c member
  have entry := checked.2 c member
  exact ⟨by simpa using entry.1.1.2,of_decide_eq_true entry.2⟩

theorem checked_fresh (b : Broker) (ids : List OriginId) (checked : (ids.all fun id => (lookup b id).isNone) = true) :
    ∀ id ∈ ids, lookup b id = none := by
  intro id member
  exact Option.isNone_iff_eq_none.mp (List.all_eq_true.mp checked id member)

theorem owner_ids_append (left right : List Owned) : ownerIds (left ++ right) = ownerIds left ++ ownerIds right := by
  simp [ownerIds]

theorem virtual_owners_nodup (s : State) (presentation : PresentationCommitId) (commands : List Command)
    (unique : (ownerIds s.owned).Nodup) (registered : ownerIds s.owned ⊆ tableIds s.broker)
    (fresh : ∀ id ∈ origins s presentation commands, lookup s.broker id = none) :
    (ownerIds (s.owned ++ batchOwners s presentation commands)).Nodup := by
  rw [owner_ids_append,batch_owner_ids,List.nodup_append]
  refine ⟨unique,origins_nodup s presentation commands,?_⟩
  intro old oldMember new newMember same
  subst old
  exact lookup_none_origin_absent s.broker new (fresh new newMember) (registered oldMember)

theorem batch_owners_grant (s : State) (presentation : PresentationCommitId) (commands : List Command) (f : Flight)
    (checked : commandsOK s f commands = true) : ∀ o ∈ batchOwners s presentation commands, o.grant = f.grant := by
  intro o member
  rcases List.mem_map.mp member with ⟨⟨id,c⟩,pair,rfl⟩
  exact (checked_commands s f commands checked).2 c (List.of_mem_zip pair).2 |>.1

theorem lifetime_bytes_uniform (owners : List Owned) (grant : Grant)
    (uniform : ∀ o ∈ owners, o.grant = grant) :
    lifetimeBytes owners = owners.length * (grant.maxCommandBytes + grant.maxCompletionBytes) := by
  induction owners with
  | nil => simp [lifetimeBytes,commandAllowance,completionAllowance]
  | cons o rest ih =>
    have head := uniform o List.mem_cons_self
    have tail := ih (fun owner member => uniform owner (List.mem_cons_of_mem o member))
    simp only [lifetimeBytes,commandAllowance,completionAllowance,List.map_cons,List.sum_cons] at tail ⊢
    rw [head]
    simp only [List.length_cons,Nat.add_mul,Nat.one_mul]
    omega

theorem batch_lifetime_bytes (s : State) (presentation : PresentationCommitId) (commands : List Command) (f : Flight)
    (checked : commandsOK s f commands = true) :
    lifetimeBytes (batchOwners s presentation commands) = commands.length * (f.grant.maxCommandBytes + f.grant.maxCompletionBytes) := by
  rw [lifetime_bytes_uniform _ f.grant (batch_owners_grant s presentation commands f checked),batch_owners_length]

/-- The configured domain-flight headroom. The supervisor derives this from its
stored reservation, which the actual beginCall guard checked before dispatch. -/
def GrantHeadroom (s : State) (grant : Grant) : Prop :=
  6 * s.owned.length + grant.maxCommands * 6 ≤ s.broker.budget.records ∧
  lifetimeBytes s.owned + grant.maxCommands * (grant.maxCommandBytes + grant.maxCompletionBytes) ≤ s.broker.budget.retainedPayloadBytes ∧
  s.owned.length + grant.maxCommands ≤ s.broker.budget.entries

theorem virtual_batch_plan (s : State) (presentation : PresentationCommitId) (commands : List Command) (f : Flight)
    (old : ResourcePlan s.owned s.broker) (registered : ownerIds s.owned ⊆ tableIds s.broker)
    (fresh : ∀ id ∈ origins s presentation commands, lookup s.broker id = none)
    (checked : commandsOK s f commands = true) (headroom : GrantHeadroom s f.grant) :
    ResourcePlan (s.owned ++ batchOwners s presentation commands) s.broker := by
  have count := (checked_commands s f commands checked).1
  have byteBound := Nat.mul_le_mul_right (f.grant.maxCommandBytes + f.grant.maxCompletionBytes) count
  have budgets := headroom
  unfold GrantHeadroom at budgets
  exact {
    lifecycle := old.lifecycle
    owner_nodup := virtual_owners_nodup s presentation commands old.owner_nodup registered fresh
    table_covered := by
      rw [owner_ids_append]
      exact subset_append (tableIds s.broker) (ownerIds s.owned) (ownerIds (batchOwners s presentation commands)) old.table_covered
    byte_credit := byte_credit_extend s.owned (batchOwners s presentation commands) s.broker old.byte_credit
    record_budget := by
      simp only [List.length_append,batch_owners_length]
      omega
    entry_budget := by
      simp only [List.length_append,batch_owners_length]
      omega
    byte_budget := by
      rw [lifetime_bytes_append,batch_lifetime_bytes s presentation commands f checked]
      omega }

theorem batch_actions_granted (s : State) (presentation : PresentationCommitId) (commands : List Command) (f : Flight)
    (checked : commandsOK s f commands = true) :
    ∀ a ∈ batchActions s presentation commands, GrantAdmission (s.owned ++ batchOwners s presentation commands) a := by
  intro a member
  rcases List.mem_map.mp member with ⟨⟨id,c⟩,pair,rfl⟩
  let owner : Owned := ⟨id,c.grant⟩
  have ownerMember : owner ∈ batchOwners s presentation commands := List.mem_map.mpr ⟨(id,c),pair,rfl⟩
  exact ⟨owner,List.mem_append_right s.owned ownerMember,rfl,
    ((checked_commands s f commands checked).2 c (List.of_mem_zip pair).2).2⟩

def deliveryActions (delivery : Option OriginId) (commit : AppCommitId) : List Action :=
  delivery.toList.map fun id => .deliveredAppCommit id commit

theorem delivery_actions_granted (owners : List Owned) (delivery : Option OriginId) (commit : AppCommitId) :
    ∀ a ∈ deliveryActions delivery commit, GrantAdmission owners a := by
  intro a member
  rcases List.mem_map.mp member with ⟨id,_,rfl⟩
  trivial

theorem accepted_actions_granted (s : State) (presentation : PresentationCommitId) (commands : List Command) (f : Flight)
    (commit : AppCommitId) (checked : commandsOK s f commands = true) :
    ∀ a ∈ batchActions s presentation commands ++ deliveryActions f.delivery commit,
      GrantAdmission (s.owned ++ batchOwners s presentation commands) a := by
  intro a member
  rcases List.mem_append.mp member with enrolled | delivered
  · exact batch_actions_granted s presentation commands f checked a enrolled
  · exact delivery_actions_granted _ f.delivery commit a delivered

theorem accepted_batch_plan (s : State) (presentation : PresentationCommitId) (commands : List Command) (f : Flight)
    (commit : AppCommitId) (old : ResourcePlan s.owned s.broker) (registered : ownerIds s.owned ⊆ tableIds s.broker)
    (fresh : ∀ id ∈ origins s presentation commands, lookup s.broker id = none)
    (checked : commandsOK s f commands = true) (headroom : GrantHeadroom s f.grant)
    (next : Broker) (accepted : batch s.broker (batchActions s presentation commands ++ deliveryActions f.delivery commit) = some next) :
    ResourcePlan (s.owned ++ batchOwners s presentation commands) next := by
  rw [← batch_embedding s.broker _ next accepted]
  exact resource_plan_run _ _ _ (virtual_batch_plan s presentation commands f old registered fresh checked headroom)
    (accepted_actions_granted s presentation commands f commit checked)

theorem accepted_batch_no_limit (s : State) (presentation : PresentationCommitId) (commands : List Command) (f : Flight)
    (commit : AppCommitId) (old : ResourcePlan s.owned s.broker) (registered : ownerIds s.owned ⊆ tableIds s.broker)
    (fresh : ∀ id ∈ origins s presentation commands, lookup s.broker id = none)
    (checked : commandsOK s f commands = true) (headroom : GrantHeadroom s f.grant) :
    NoResourceTrace s.broker (batchActions s presentation commands ++ deliveryActions f.delivery commit) :=
  resource_plan_trace_no_limit _ _ _ (virtual_batch_plan s presentation commands f old registered fresh checked headroom)
    (accepted_actions_granted s presentation commands f commit checked)

theorem broker_step_budget (b : Broker) (a : Action) : (LakeportSession.step b a).state.budget = b.budget := by
  cases a <;> simp only [LakeportSession.step,enroll,releaseRecorded,commitBegin,withdraw,markUnknown,complete,deliveredAppCommit]
  all_goals repeat' first | (solve | rfl) | split | dsimp only

theorem broker_run_budget (b : Broker) (actions : List Action) : (LakeportSession.run b actions).budget = b.budget := by
  induction actions generalizing b with
  | nil => rfl
  | cons a rest ih => exact (ih _).trans (broker_step_budget b a)

def withdrawalActions (b : Broker) (ids : List OriginId) : List Action :=
  ids.filterMap fun id => if b.handedOut.contains id then none else some (.withdraw id)

theorem withdrawal_actions_granted (owners : List Owned) (b : Broker) (ids : List OriginId) :
    ∀ a ∈ withdrawalActions b ids, GrantAdmission owners a := by
  intro a member
  rcases List.mem_filterMap.mp member with ⟨id,_,found⟩
  split at found <;> cases found <;> trivial

def orphanActions (b : Broker) (dispositions : List Disposition) : List Action :=
  dispositions.filterMap fun d => match d with
    | .orphan origin => if b.handedOut.contains origin then none else some (.withdraw origin)
    | .rebind _ _ => none

theorem orphan_actions_granted (owners : List Owned) (b : Broker) (dispositions : List Disposition) :
    ∀ a ∈ orphanActions b dispositions, GrantAdmission owners a := by
  intro a member
  rcases List.mem_filterMap.mp member with ⟨d,_,found⟩
  cases d with
  | orphan id =>
    simp at found
    rw [← found.2]
    trivial
  | rebind _ _ => simp at found

end LakeportSession.Supervisor.Reservation
