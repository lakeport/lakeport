import LakeportSession.Broker
namespace LakeportSession
inductive Action where
  | enroll (id : OriginId) (p : Payload)
  | releaseRecorded (id : OriginId)
  | commitBegin (id : OriginId)
  | withdraw (id : OriginId)
  | markUnknown (id : OriginId)
  | complete (id : OriginId) (p : Payload)
  | deliveredAppCommit (id : OriginId) (app : AppCommitId)
  deriving DecidableEq
def step (s : Broker) : Action → Reply
  | .enroll id p => enroll s id p
  | .releaseRecorded id => releaseRecorded s id
  | .commitBegin id => commitBegin s id
  | .withdraw id => withdraw s id
  | .markUnknown id => markUnknown s id
  | .complete id p => complete s id p
  | .deliveredAppCommit id app => deliveredAppCommit s id app
def run (s : Broker) : List Action → Broker
  | [] => s
  | a :: rest => run (step s a).state rest

def WithinBudget (s : Broker) : Prop :=
  s.table.length ≤ s.budget.entries ∧ recordCount s ≤ s.budget.records ∧
  retainedPayloadBytes s ≤ s.budget.retainedPayloadBytes

theorem budget_step (s : Broker) (a : Action) (h : WithinBudget s) :
    WithinBudget (step s a).state := by
  cases a <;> simp only [step, enroll, releaseRecorded, commitBegin, withdraw,
    markUnknown, complete, deliveredAppCommit] <;>
    repeat first | split | simp_all [accept, reject]
  all_goals try simp_all [reject]
  all_goals have hb : room s = true := by simp_all
  all_goals have hb' : recordCount s + 1 ≤ s.budget.records := of_decide_eq_true hb
  all_goals simp [WithinBudget, room, recordCount, retainedPayloadBytes,
    List.length_append, List.map_append, List.sum_append, payloadBytes] at *
  all_goals omega

theorem budget_trace (s : Broker) (as : List Action) (h : WithinBudget s) :
    WithinBudget (run s as) := by
  induction as generalizing s with
  | nil => exact h
  | cons a as ih => exact ih _ (budget_step s a h)

theorem init_within_budget (b : Budget) : WithinBudget (init b) := by
  simp [WithinBudget, init, recordCount, retainedPayloadBytes]

theorem reject_exact (s : Broker) (e : Error) :
    (reject s e).state = s ∧ (reject s e).go = none := by exact ⟨rfl, rfl⟩

theorem rejection_exact_old (s : Broker) (a : Action)
    (h : (step s a).error ≠ none) :
    (step s a).state = s ∧ (step s a).go = none := by
  cases a <;> simp only [step, enroll, releaseRecorded, commitBegin, withdraw,
    markUnknown, complete, deliveredAppCommit] at * <;>
    repeat first | split at * | simp_all [accept, reject]

theorem peek_repeatable (s : Broker) (id : OriginId) :
    (s, peek s id).1 = s := rfl

theorem handout_blocks (s : Broker) (id : OriginId)
    (h : id ∈ s.handedOut) : eligible s id = false := by
  simp_all [eligible]

theorem handed_monotone (s : Broker) (a : Action) :
    ∀ id, id ∈ s.handedOut → id ∈ (step s a).state.handedOut := by
  cases a <;> simp only [step, enroll, releaseRecorded, commitBegin, withdraw,
    markUnknown, complete, deliveredAppCommit] <;>
    repeat first | split | simp_all [accept, reject]

theorem handout_nodup_step (s : Broker) (a : Action)
    (h : s.handedOut.Nodup) : (step s a).state.handedOut.Nodup := by
  cases a <;> simp only [step, enroll, releaseRecorded, commitBegin, withdraw,
    markUnknown, complete, deliveredAppCommit] <;>
    repeat first | split | simp_all [accept, reject, eligible, List.nodup_append]
  all_goals try simp_all [reject]
  intro a ha he
  subst a
  simp_all

theorem handout_delta (s : Broker) (a : Action) :
    (step s a).state.handedOut = s.handedOut ++
      ((step s a).go.toList.map Go.origin) := by
  cases a <;> simp only [step, enroll, releaseRecorded, commitBegin, withdraw,
    markUnknown, complete, deliveredAppCommit] <;>
    repeat first | split | simp_all [accept, reject]

def goIds (s : Broker) : List Action → List OriginId
  | [] => []
  | a :: rest => (step s a).go.toList.map Go.origin ++ goIds (step s a).state rest

theorem trace_handout_delta (s : Broker) (as : List Action) :
    (run s as).handedOut = s.handedOut ++ goIds s as := by
  induction as generalizing s with
  | nil => simp [run, goIds]
  | cons a as ih =>
    simp only [run, goIds, ih, handout_delta, List.append_assoc]

theorem trace_handout_ids_nodup (s : Broker) (as : List Action)
    (h : s.handedOut.Nodup) : (run s as).handedOut.Nodup := by
  induction as generalizing s with
  | nil => exact h
  | cons a as ih => exact ih _ (handout_nodup_step s a h)

theorem emitted_go_ids_nodup (s : Broker) (as : List Action)
    (h : s.handedOut.Nodup) : (goIds s as).Nodup := by
  have hn := trace_handout_ids_nodup s as h
  rw [trace_handout_delta] at hn
  exact (List.nodup_append.mp hn).2.1

theorem init_unique (b : Budget) : ((init b).table.map Entry.origin).Nodup := by
  simp [init]

theorem trace_handout_retained (s : Broker) (as : List Action) (id : OriginId)
    (h : id ∈ s.handedOut) : id ∈ (run s as).handedOut := by
  induction as generalizing s with
  | nil => exact h
  | cons a as ih => exact ih _ (handed_monotone s a id h)

theorem already_handed_never_go (s : Broker) (as : List Action) (id : OriginId)
    (h : id ∈ s.handedOut) : (commitBegin (run s as) id).go = none := by
  simp [commitBegin, handout_blocks _ _ (trace_handout_retained s as id h), reject]

theorem go_requires_eligible (s : Broker) (id : OriginId) (g : Go)
    (h : (commitBegin s id).go = some g) : g.origin = id ∧ eligible s id = true := by
  simp only [commitBegin] at h
  repeat first | split at h | simp_all [reject]
  all_goals try simp_all [reject]
  cases h
  rfl

theorem successful_withdrawal_not_handed (s : Broker) (id : OriginId)
    (h : (withdraw s id).error = none) : id ∉ s.handedOut := by
  simp only [withdraw] at h
  repeat first | split at h | simp_all [accept, reject]

theorem withdrawal_after_handout (s : Broker) (id : OriginId)
    (h : id ∈ s.handedOut) : (withdraw s id).state = s ∧
      (withdraw s id).error ≠ none := by
  simp only [withdraw]
  split <;> simp_all [reject]

theorem unknown_no_resend (s : Broker) (id : OriginId)
    (h : id ∈ s.handedOut) : eligible (markUnknown s id).state id = false := by
  apply handout_blocks
  exact handed_monotone s (.markUnknown id) id h

theorem no_eligibility_restoration (s : Broker) (as : List Action) (id : OriginId)
    (h : id ∈ s.handedOut) : eligible (run s as) id = false :=
  handout_blocks _ _ (trace_handout_retained s as id h)

theorem withdrawn_monotone (s : Broker) (a : Action) :
    ∀ id, id ∈ s.withdrawn → id ∈ (step s a).state.withdrawn := by
  cases a <;> simp only [step, enroll, releaseRecorded, commitBegin, withdraw,
    markUnknown, complete, deliveredAppCommit] <;>
    repeat first | split | simp_all [accept, reject]

theorem withdrawn_trace_blocks (s : Broker) (as : List Action) (id : OriginId)
    (h : id ∈ s.withdrawn) : eligible (run s as) id = false := by
  have hr : id ∈ (run s as).withdrawn := by
    induction as generalizing s with
    | nil => exact h
    | cons a as ih => exact ih _ (withdrawn_monotone s a id h)
  simp_all [eligible]

theorem completed_no_new_unknown (s : Broker) (id : OriginId)
    (h : (completionFor s id).isSome = true) : (markUnknown s id).state = s := by
  simp [markUnknown, h, reject]

theorem lookup_none_origin_absent (s : Broker) (id : OriginId)
    (h : lookup s id = none) : id ∉ s.table.map Entry.origin := by
  simp only [lookup, Option.map_eq_none_iff, List.find?_eq_none] at h
  simp only [List.mem_map]
  rintro ⟨e, he, hid⟩
  have hn := h e he
  simp_all

theorem unique_origins_step (s : Broker) (a : Action)
    (h : (s.table.map Entry.origin).Nodup) :
    ((step s a).state.table.map Entry.origin).Nodup := by
  cases a <;> simp only [step, enroll, releaseRecorded, commitBegin, withdraw,
    markUnknown, complete, deliveredAppCommit] <;>
    repeat first | split | simp_all [accept, reject]
  all_goals try simp_all [reject]
  simp only [List.nodup_append]
  refine ⟨h, by simp, ?_⟩
  intro a ha b hb
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hb
  subst b
  have hn := lookup_none_origin_absent s _ (by assumption)
  intro he
  subst a
  exact hn ha

theorem unique_origins_trace (s : Broker) (as : List Action)
    (h : (s.table.map Entry.origin).Nodup) :
    ((run s as).table.map Entry.origin).Nodup := by
  induction as generalizing s with
  | nil => exact h
  | cons a as ih => exact ih _ (unique_origins_step s a h)

theorem lookup_append (s : Broker) (extra : List Entry) (id : OriginId) (p : Payload)
    (h : lookup s id = some p) : lookup {s with table := s.table ++ extra} id = some p := by
  unfold lookup at *
  cases he : s.table.find? (fun e => e.origin == id) with
  | none => simp [he] at h
  | some e => simpa [List.find?_append, he] using h

theorem immutable_payload_step (s : Broker) (a : Action) (id : OriginId) (p : Payload)
    (h : lookup s id = some p) : lookup (step s a).state id = some p := by
  cases a <;> simp only [step, enroll, releaseRecorded, commitBegin, withdraw,
    markUnknown, complete, deliveredAppCommit] <;>
    repeat first | split | simp_all [accept, reject]
  all_goals first | exact lookup_append s _ id p h | simpa [lookup, reject] using h

theorem immutable_payload_trace (s : Broker) (as : List Action) (id : OriginId) (p : Payload)
    (h : lookup s id = some p) : lookup (run s as) id = some p := by
  induction as generalizing s with
  | nil => exact h
  | cons a as ih => exact ih _ (immutable_payload_step s a id p h)
end LakeportSession
