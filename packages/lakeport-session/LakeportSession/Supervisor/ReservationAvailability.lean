import LakeportSession.Supervisor.SupervisorReservation
namespace LakeportSession.Supervisor.Reservation
set_option autoImplicit false

/-- The attempted batch is covered BEFORE asking publishActions whether the
whole batch succeeds. Semantic eligibility is separate; no success or desired
capacity premise is supplied by a port. -/
theorem bootstrap_accepted_attempt_no_resource (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) (f : Flight) (a : Accepted)
    (pending : (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).flight = some f)
    (domain : f.token.purpose = .input ∨ f.token.purpose = .delivery ∨ f.token.purpose = .drainObserver)
    (checked : commandsOK (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) f a.commands = true)
    (fresh : ((origins (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) a.presentation a.commands).all
      fun id => (lookup (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).broker id).isNone) = true) :
    NoResourceTrace (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).broker
      (batchActions (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) a.presentation a.commands ++ deliveryActions f.delivery a.appCommit) := by
  let current := trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages
  have invariant : SupervisorReserve current := bootstrap_trace_reserve binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages
  exact accepted_batch_no_limit current a.presentation a.commands f a.appCommit invariant.journal_plan invariant.registered
    (checked_fresh current.broker _ fresh) checked (pending_grant_headroom current f invariant pending domain)

theorem non_payload_granted (owners : List Owned) (a : Action) (stable : NoPayloadChange a) : GrantAdmission owners a := by
  cases a <;> simp_all [NoPayloadChange,GrantAdmission]

/-- Covers existing-origin record capacity, without claiming that an absent,
conflicting or wrong-phase instruction becomes semantically admissible. -/
theorem bootstrap_existing_lifecycle_no_resource (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) (a : Action) (stable : NoPayloadChange a) :
    (LakeportSession.step (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).broker a).error ≠ some LakeportSession.Error.resourceLimit := by
  have invariant := bootstrap_trace_reserve binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages
  exact resource_plan_no_limit _ _ a invariant.journal_plan (non_payload_granted _ a stable)

theorem bootstrap_completion_no_resource (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) (id : OriginId) (p : Payload) (o : Owned)
    (selected : (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).owned.find? (fun owner => owner.origin == id) = some o)
    (bounded : payloadBytes p ≤ o.grant.maxCompletionBytes) :
    (complete (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).broker id p).error ≠ some LakeportSession.Error.resourceLimit := by
  have invariant := bootstrap_trace_reserve binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages
  exact resource_plan_no_limit _ _ (.complete id p) invariant.journal_plan
    (completion_action_granted _ o id p selected bounded (.complete id p) List.mem_cons_self)

/-- A failed semantic leg is distinct from a missing reservation. This closed
trace predicate records only the three non-resource frozen broker errors. -/
def SemanticFailure (b : Broker) : List Action → Prop
  | [] => False
  | a :: rest =>
    ((LakeportSession.step b a).error = some LakeportSession.Error.absent ∨
     (LakeportSession.step b a).error = some LakeportSession.Error.conflict ∨
     (LakeportSession.step b a).error = some LakeportSession.Error.wrongPhase) ∨
    ((LakeportSession.step b a).error = none ∧ SemanticFailure (LakeportSession.step b a).state rest)

theorem failed_batch_is_semantic (b : Broker) (actions : List Action)
    (capacity : NoResourceTrace b actions) (failed : batch b actions = none) : SemanticFailure b actions := by
  induction actions generalizing b with
  | nil => simp [batch] at failed
  | cons a rest ih =>
    cases error : (LakeportSession.step b a).error with
    | none =>
      have tail : batch (LakeportSession.step b a).state rest = none := by simpa [batch,error] using failed
      exact Or.inr ⟨error,ih _ capacity.2 tail⟩
    | some reason =>
      cases reason with
      | absent => exact Or.inl (Or.inl error)
      | conflict => exact Or.inl (Or.inr (Or.inl error))
      | wrongPhase => exact Or.inl (Or.inr (Or.inr error))
      | resourceLimit => exact False.elim (capacity.1 error)

theorem failed_publication_is_semantic (s : State) (actions : List Action)
    (capacity : NoResourceTrace s.broker actions) (failed : publishActions s actions = none) : SemanticFailure s.broker actions := by
  apply failed_batch_is_semantic s.broker actions capacity
  simpa only [publishActions,Option.map_eq_none_iff] using failed

end LakeportSession.Supervisor.Reservation
