import LakeportSession.Supervisor.Proofs
import Init.Data.List.Perm
namespace LakeportSession.Supervisor.Reservation
set_option autoImplicit false

def tableIds (b : Broker) : List OriginId := b.table.map Entry.origin
def completionIds (b : Broker) : List OriginId := b.completions.map Completion.origin
def deliveryIds (b : Broker) : List OriginId := b.deliveries.map Delivery.origin

/-- Six logical record channels. Handout and withdrawal share one slot because
both cannot occur for the same origin. Unknown and completion can coexist. -/
def channels (b : Broker) : List (List OriginId) :=
  [tableIds b,b.released,b.handedOut ++ b.withdrawn,b.unknown,completionIds b,deliveryIds b]

/-- These properties are proved from actual broker transitions and bootstrap;
they are not retained supervisor fields or supplied port evidence. -/
structure Lifecycle (b : Broker) : Prop where
  table_nodup : (tableIds b).Nodup
  released_nodup : b.released.Nodup
  handed_withdrawn_nodup : (b.handedOut ++ b.withdrawn).Nodup
  unknown_nodup : b.unknown.Nodup
  completion_nodup : (completionIds b).Nodup
  delivery_nodup : (deliveryIds b).Nodup
  released_table : b.released ⊆ tableIds b
  handed_released : b.handedOut ⊆ b.released
  withdrawn_table : b.withdrawn ⊆ tableIds b
  unknown_handed : b.unknown ⊆ b.handedOut
  completion_handed : completionIds b ⊆ b.handedOut
  delivery_completion : deliveryIds b ⊆ completionIds b

theorem append_nodup (xs : List OriginId) (id : OriginId) (h : xs.Nodup) (fresh : id ∉ xs) :
    (xs ++ [id]).Nodup := by
  rw [List.nodup_append]
  refine ⟨h,by simp,?_⟩
  intro a ha b hb eq
  simp only [List.mem_singleton] at hb
  subst b
  subst a
  exact fresh ha

theorem append_subset (xs ys : List OriginId) (id : OriginId) (h : xs ⊆ ys) (member : id ∈ ys) :
    xs ++ [id] ⊆ ys := by
  intro a ha
  rcases List.mem_append.mp ha with old | last
  · exact h old
  · simp only [List.mem_singleton] at last
    subst a
    exact member

theorem subset_append (xs ys extra : List OriginId) (h : xs ⊆ ys) : xs ⊆ ys ++ extra := by
  intro id hi
  exact List.mem_append_left _ (h hi)

theorem lookup_some_table (b : Broker) (id : OriginId) (p : Payload) (hp : lookup b id = some p) :
    id ∈ tableIds b := by
  unfold lookup at hp
  rcases Option.map_eq_some_iff.mp hp with ⟨entry,found,_⟩
  have member := List.mem_of_find?_eq_some found
  have same := List.find?_some found
  exact List.mem_map.mpr ⟨entry,member,by simpa using same⟩

theorem lookup_present_table (b : Broker) (id : OriginId) (hp : lookup b id ≠ none) : id ∈ tableIds b := by
  cases found : lookup b id with
  | none => exact False.elim (hp found)
  | some p => exact lookup_some_table b id p found

theorem completion_none_absent (b : Broker) (id : OriginId) (hp : completionFor b id = none) :
    id ∉ completionIds b := by
  simp only [completionFor,Option.map_eq_none_iff,List.find?_eq_none] at hp
  simp only [completionIds,List.mem_map]
  rintro ⟨entry,member,same⟩
  have different := hp entry member
  simp_all

theorem completion_some_member (b : Broker) (id : OriginId) (p : Payload) (hp : completionFor b id = some p) :
    id ∈ completionIds b := by
  unfold completionFor at hp
  rcases Option.map_eq_some_iff.mp hp with ⟨entry,found,_⟩
  have member := List.mem_of_find?_eq_some found
  have same := List.find?_some found
  exact List.mem_map.mpr ⟨entry,member,by simpa using same⟩

theorem completion_present_member (b : Broker) (id : OriginId) (hp : completionFor b id ≠ none) :
    id ∈ completionIds b := by
  cases found : completionFor b id with
  | none => exact False.elim (hp found)
  | some p => exact completion_some_member b id p found

theorem delivery_none_absent (b : Broker) (id : OriginId)
    (hp : b.deliveries.find? (fun d => d.origin == id) = none) : id ∉ deliveryIds b := by
  simp only [List.find?_eq_none] at hp
  simp only [deliveryIds,List.mem_map]
  rintro ⟨entry,member,same⟩
  have different := hp entry member
  simp_all

theorem lifecycle_init (budget : Budget) : Lifecycle (init budget) := by
  constructor <;> simp [tableIds,completionIds,deliveryIds,init]

theorem lifecycle_enroll_append (b : Broker) (id : OriginId) (p : Payload) (h : Lifecycle b)
    (fresh : id ∉ tableIds b) : Lifecycle {b with table := b.table ++ [⟨id,p⟩]} := by
  exact {
    table_nodup := by simpa only [tableIds,List.map_append,List.map_cons,List.map_nil] using append_nodup (tableIds b) id h.table_nodup fresh
    released_nodup := h.released_nodup
    handed_withdrawn_nodup := h.handed_withdrawn_nodup
    unknown_nodup := h.unknown_nodup
    completion_nodup := h.completion_nodup
    delivery_nodup := h.delivery_nodup
    released_table := by simpa only [tableIds,List.map_append,List.map_cons,List.map_nil] using subset_append b.released (tableIds b) [id] h.released_table
    handed_released := h.handed_released
    withdrawn_table := by simpa only [tableIds,List.map_append,List.map_cons,List.map_nil] using subset_append b.withdrawn (tableIds b) [id] h.withdrawn_table
    unknown_handed := h.unknown_handed
    completion_handed := h.completion_handed
    delivery_completion := h.delivery_completion }

theorem lifecycle_release_append (b : Broker) (id : OriginId) (h : Lifecycle b)
    (member : id ∈ tableIds b) (fresh : id ∉ b.released) : Lifecycle {b with released := b.released ++ [id]} := by
  exact {
    table_nodup := h.table_nodup
    released_nodup := append_nodup b.released id h.released_nodup fresh
    handed_withdrawn_nodup := h.handed_withdrawn_nodup
    unknown_nodup := h.unknown_nodup
    completion_nodup := h.completion_nodup
    delivery_nodup := h.delivery_nodup
    released_table := append_subset b.released (tableIds b) id h.released_table member
    handed_released := subset_append b.handedOut b.released [id] h.handed_released
    withdrawn_table := h.withdrawn_table
    unknown_handed := h.unknown_handed
    completion_handed := h.completion_handed
    delivery_completion := h.delivery_completion }

theorem lifecycle_handout_append (b : Broker) (id : OriginId) (h : Lifecycle b)
    (released : id ∈ b.released) (notHanded : id ∉ b.handedOut) (notWithdrawn : id ∉ b.withdrawn) :
    Lifecycle {b with handedOut := b.handedOut ++ [id]} := by
  have split := List.nodup_append.mp h.handed_withdrawn_nodup
  have joint : ((b.handedOut ++ [id]) ++ b.withdrawn).Nodup := by
    rw [List.nodup_append]
    refine ⟨append_nodup b.handedOut id split.1 notHanded,split.2.1,?_⟩
    intro a ha c hc same
    rcases List.mem_append.mp ha with old | new
    · exact split.2.2 a old c hc same
    · simp only [List.mem_singleton] at new
      subst a
      subst c
      exact notWithdrawn hc
  exact {
    table_nodup := h.table_nodup
    released_nodup := h.released_nodup
    handed_withdrawn_nodup := joint
    unknown_nodup := h.unknown_nodup
    completion_nodup := h.completion_nodup
    delivery_nodup := h.delivery_nodup
    released_table := h.released_table
    handed_released := append_subset b.handedOut b.released id h.handed_released released
    withdrawn_table := h.withdrawn_table
    unknown_handed := subset_append b.unknown b.handedOut [id] h.unknown_handed
    completion_handed := subset_append (completionIds b) b.handedOut [id] h.completion_handed
    delivery_completion := h.delivery_completion }

theorem lifecycle_withdraw_append (b : Broker) (id : OriginId) (h : Lifecycle b)
    (member : id ∈ tableIds b) (notHanded : id ∉ b.handedOut) (notWithdrawn : id ∉ b.withdrawn) :
    Lifecycle {b with withdrawn := b.withdrawn ++ [id]} := by
  have fresh : id ∉ b.handedOut ++ b.withdrawn := by
    intro present
    rcases List.mem_append.mp present with handed | withdrawn
    · exact notHanded handed
    · exact notWithdrawn withdrawn
  exact {
    table_nodup := h.table_nodup
    released_nodup := h.released_nodup
    handed_withdrawn_nodup := by simpa only [List.append_assoc] using append_nodup (b.handedOut ++ b.withdrawn) id h.handed_withdrawn_nodup fresh
    unknown_nodup := h.unknown_nodup
    completion_nodup := h.completion_nodup
    delivery_nodup := h.delivery_nodup
    released_table := h.released_table
    handed_released := h.handed_released
    withdrawn_table := append_subset b.withdrawn (tableIds b) id h.withdrawn_table member
    unknown_handed := h.unknown_handed
    completion_handed := h.completion_handed
    delivery_completion := h.delivery_completion }

theorem lifecycle_unknown_append (b : Broker) (id : OriginId) (h : Lifecycle b)
    (handed : id ∈ b.handedOut) (fresh : id ∉ b.unknown) : Lifecycle {b with unknown := b.unknown ++ [id]} := by
  exact {
    table_nodup := h.table_nodup
    released_nodup := h.released_nodup
    handed_withdrawn_nodup := h.handed_withdrawn_nodup
    unknown_nodup := append_nodup b.unknown id h.unknown_nodup fresh
    completion_nodup := h.completion_nodup
    delivery_nodup := h.delivery_nodup
    released_table := h.released_table
    handed_released := h.handed_released
    withdrawn_table := h.withdrawn_table
    unknown_handed := append_subset b.unknown b.handedOut id h.unknown_handed handed
    completion_handed := h.completion_handed
    delivery_completion := h.delivery_completion }

theorem lifecycle_complete_append (b : Broker) (id : OriginId) (p : Payload) (h : Lifecycle b)
    (handed : id ∈ b.handedOut) (fresh : id ∉ completionIds b) : Lifecycle {b with completions := b.completions ++ [⟨id,p⟩]} := by
  exact {
    table_nodup := h.table_nodup
    released_nodup := h.released_nodup
    handed_withdrawn_nodup := h.handed_withdrawn_nodup
    unknown_nodup := h.unknown_nodup
    completion_nodup := by simpa only [completionIds,List.map_append,List.map_cons,List.map_nil] using append_nodup (completionIds b) id h.completion_nodup fresh
    delivery_nodup := h.delivery_nodup
    released_table := h.released_table
    handed_released := h.handed_released
    withdrawn_table := h.withdrawn_table
    unknown_handed := h.unknown_handed
    completion_handed := by simpa only [completionIds,List.map_append,List.map_cons,List.map_nil] using append_subset (completionIds b) b.handedOut id h.completion_handed handed
    delivery_completion := by simpa only [completionIds,deliveryIds,List.map_append,List.map_cons,List.map_nil] using subset_append (deliveryIds b) (completionIds b) [id] h.delivery_completion }

theorem lifecycle_deliver_append (b : Broker) (id : OriginId) (app : AppCommitId) (h : Lifecycle b)
    (completed : id ∈ completionIds b) (fresh : id ∉ deliveryIds b) : Lifecycle {b with deliveries := b.deliveries ++ [⟨id,app⟩]} := by
  exact {
    table_nodup := h.table_nodup
    released_nodup := h.released_nodup
    handed_withdrawn_nodup := h.handed_withdrawn_nodup
    unknown_nodup := h.unknown_nodup
    completion_nodup := h.completion_nodup
    delivery_nodup := by simpa only [deliveryIds,List.map_append,List.map_cons,List.map_nil] using append_nodup (deliveryIds b) id h.delivery_nodup fresh
    released_table := h.released_table
    handed_released := h.handed_released
    withdrawn_table := h.withdrawn_table
    unknown_handed := h.unknown_handed
    completion_handed := h.completion_handed
    delivery_completion := by simpa only [deliveryIds,completionIds,List.map_append,List.map_cons,List.map_nil] using append_subset (deliveryIds b) (completionIds b) id h.delivery_completion completed }

theorem lifecycle_enroll (b : Broker) (id : OriginId) (p : Payload) (h : Lifecycle b) :
    Lifecycle (enroll b id p).state := by
  unfold enroll
  repeat' first
    | (solve | exact h)
    | (solve | exact lifecycle_enroll_append b id p h (lookup_none_origin_absent b id (by assumption)))
    | split
    | dsimp only

theorem lifecycle_release (b : Broker) (id : OriginId) (h : Lifecycle b) :
    Lifecycle (releaseRecorded b id).state := by
  unfold releaseRecorded
  repeat' first
    | (solve | exact h)
    | (solve | exact lifecycle_release_append b id h (lookup_present_table b id (by simp_all)) (by simp_all))
    | split
    | dsimp only

theorem lifecycle_handout (b : Broker) (id : OriginId) (h : Lifecycle b) :
    Lifecycle (commitBegin b id).state := by
  unfold commitBegin
  repeat' first
    | (solve | exact h)
    | (solve | exact lifecycle_handout_append b id h (by simp_all [eligible]) (by simp_all [eligible]) (by simp_all [eligible]))
    | split
    | dsimp only

theorem lifecycle_withdraw (b : Broker) (id : OriginId) (h : Lifecycle b) :
    Lifecycle (withdraw b id).state := by
  unfold withdraw
  repeat' first
    | (solve | exact h)
    | (solve | exact lifecycle_withdraw_append b id h (lookup_present_table b id (by simp_all)) (by simp_all) (by simp_all))
    | split
    | dsimp only

theorem lifecycle_unknown (b : Broker) (id : OriginId) (h : Lifecycle b) :
    Lifecycle (markUnknown b id).state := by
  unfold markUnknown
  repeat' first
    | (solve | exact h)
    | (solve | exact lifecycle_unknown_append b id h (by simp_all) (by simp_all))
    | split
    | dsimp only

theorem lifecycle_complete (b : Broker) (id : OriginId) (p : Payload) (h : Lifecycle b) :
    Lifecycle (complete b id p).state := by
  unfold complete
  repeat' first
    | (solve | exact h)
    | (solve | exact lifecycle_complete_append b id p h (by simp_all) (completion_none_absent b id (by assumption)))
    | split
    | dsimp only

theorem lifecycle_deliver (b : Broker) (id : OriginId) (app : AppCommitId) (h : Lifecycle b) :
    Lifecycle (deliveredAppCommit b id app).state := by
  unfold deliveredAppCommit
  repeat' first
    | (solve | exact h)
    | (solve | exact lifecycle_deliver_append b id app h (completion_present_member b id (by simp_all)) (delivery_none_absent b id (by assumption)))
    | split
    | dsimp only

theorem lifecycle_step (b : Broker) (a : Action) (h : Lifecycle b) : Lifecycle (LakeportSession.step b a).state := by
  cases a with
  | enroll id p => exact lifecycle_enroll b id p h
  | releaseRecorded id => exact lifecycle_release b id h
  | commitBegin id => exact lifecycle_handout b id h
  | withdraw id => exact lifecycle_withdraw b id h
  | markUnknown id => exact lifecycle_unknown b id h
  | complete id p => exact lifecycle_complete b id p h
  | deliveredAppCommit id app => exact lifecycle_deliver b id app h

theorem lifecycle_run (b : Broker) (actions : List Action) (h : Lifecycle b) : Lifecycle (LakeportSession.run b actions) := by
  induction actions generalizing b with
  | nil => exact h
  | cons a rest ih => exact ih _ (lifecycle_step b a h)

theorem bootstrap_lifecycle (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) :
    Lifecycle (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).broker := by
  rw [trace_broker_embedding]
  exact lifecycle_run _ _ (lifecycle_init budget)

theorem handed_table (b : Broker) (h : Lifecycle b) : b.handedOut ⊆ tableIds b := by
  intro id hi
  exact h.released_table (h.handed_released hi)

theorem handed_withdrawn_table (b : Broker) (h : Lifecycle b) : b.handedOut ++ b.withdrawn ⊆ tableIds b := by
  intro id hi
  rcases List.mem_append.mp hi with handed | withdrawn
  · exact handed_table b h handed
  · exact h.withdrawn_table withdrawn

theorem unknown_table (b : Broker) (h : Lifecycle b) : b.unknown ⊆ tableIds b := by
  intro id hi
  exact handed_table b h (h.unknown_handed hi)

theorem completion_table (b : Broker) (h : Lifecycle b) : completionIds b ⊆ tableIds b := by
  intro id hi
  exact handed_table b h (h.completion_handed hi)

theorem delivery_table (b : Broker) (h : Lifecycle b) : deliveryIds b ⊆ tableIds b := by
  intro id hi
  exact completion_table b h (h.delivery_completion hi)

theorem channel_nodup (b : Broker) (h : Lifecycle b) (lane : List OriginId) (member : lane ∈ channels b) : lane.Nodup := by
  simp only [channels,List.mem_cons,List.not_mem_nil,or_false] at member
  rcases member with rfl | rfl | rfl | rfl | rfl | rfl
  · exact h.table_nodup
  · exact h.released_nodup
  · exact h.handed_withdrawn_nodup
  · exact h.unknown_nodup
  · exact h.completion_nodup
  · exact h.delivery_nodup

theorem channel_table (b : Broker) (h : Lifecycle b) (lane : List OriginId) (member : lane ∈ channels b) : lane ⊆ tableIds b := by
  simp only [channels,List.mem_cons,List.not_mem_nil,or_false] at member
  rcases member with rfl | rfl | rfl | rfl | rfl | rfl
  · exact List.Subset.refl _
  · exact h.released_table
  · exact handed_withdrawn_table b h
  · exact unknown_table b h
  · exact completion_table b h
  · exact delivery_table b h

theorem channel_lengths (b : Broker) (h : Lifecycle b) :
    b.released.length ≤ b.table.length ∧
    b.handedOut.length + b.withdrawn.length ≤ b.table.length ∧
    b.unknown.length ≤ b.table.length ∧ b.completions.length ≤ b.table.length ∧
    b.deliveries.length ≤ b.table.length := by
  refine ⟨?_,?_,?_,?_,?_⟩
  · simpa only [tableIds,List.length_map] using h.released_nodup.length_le_of_subset h.released_table
  · simpa only [tableIds,List.length_map,List.length_append] using h.handed_withdrawn_nodup.length_le_of_subset (handed_withdrawn_table b h)
  · simpa only [tableIds,List.length_map] using h.unknown_nodup.length_le_of_subset (unknown_table b h)
  · simpa only [tableIds,completionIds,List.length_map] using h.completion_nodup.length_le_of_subset (completion_table b h)
  · simpa only [tableIds,deliveryIds,List.length_map] using h.delivery_nodup.length_le_of_subset (delivery_table b h)

theorem record_count_bound (b : Broker) (h : Lifecycle b) : recordCount b ≤ 6 * b.table.length := by
  have bounds := channel_lengths b h
  unfold recordCount
  omega

/-- A concrete still-missing record on an existing origin supplies an actual slot.
The append proof is essential: the coarse six-per-origin bound alone is weaker. -/
theorem channel_missing_slot (b : Broker) (h : Lifecycle b) (lane : List OriginId)
    (member : lane ∈ channels b) (id : OriginId) (known : id ∈ tableIds b) (missing : id ∉ lane) :
    lane.length + 1 ≤ b.table.length := by
  have unique := append_nodup lane id (channel_nodup b h lane member) missing
  have subset := append_subset lane (tableIds b) id (channel_table b h lane member) known
  simpa only [List.length_append,List.length_singleton,tableIds,List.length_map] using unique.length_le_of_subset subset

theorem record_count_missing_slot (b : Broker) (h : Lifecycle b) (lane : List OriginId)
    (member : lane ∈ channels b) (id : OriginId) (known : id ∈ tableIds b) (missing : id ∉ lane) :
    recordCount b + 1 ≤ 6 * b.table.length := by
  have slot := channel_missing_slot b h lane member id known missing
  have bounds := channel_lengths b h
  simp only [channels,List.mem_cons,List.not_mem_nil,or_false] at member
  rcases member with rfl | rfl | rfl | rfl | rfl | rfl
  all_goals try simp only [tableIds,completionIds,deliveryIds,List.length_map,List.length_append] at slot
  all_goals unfold recordCount
  all_goals omega

theorem bootstrap_record_count_bound (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) :
    recordCount (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).broker ≤
      6 * (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).broker.table.length :=
  record_count_bound _ (bootstrap_lifecycle binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages)

end LakeportSession.Supervisor.Reservation
