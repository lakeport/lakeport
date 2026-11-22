import LakeportSession.Supervisor.DriverReservations
import LakeportSession.Supervisor.ReservationAvailability
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation

theorem owner_origin_unique (owners : List Owned) (unique : (ownerIds owners).Nodup)
    (a b : Owned) (first : a ∈ owners) (second : b ∈ owners) (origin : a.origin = b.origin) : a = b := by
  induction owners with
  | nil => cases first
  | cons head rest ih =>
    have separated : head.origin ∉ ownerIds rest ∧ (ownerIds rest).Nodup := by
      simpa only [ownerIds,List.map_cons,List.nodup_cons] using unique
    rcases List.mem_cons.mp first with equal | tailFirst
    · subst a
      rcases List.mem_cons.mp second with equal | tailSecond
      · exact equal.symm
      · have member : b.origin ∈ ownerIds rest := List.mem_map.mpr ⟨b,tailSecond,rfl⟩
        rw [←origin] at member
        exact False.elim (separated.1 member)
    · rcases List.mem_cons.mp second with equal | tailSecond
      · subst b
        have member : a.origin ∈ ownerIds rest := List.mem_map.mpr ⟨a,tailFirst,rfl⟩
        rw [origin] at member
        exact False.elim (separated.1 member)
      · exact ih separated.2 tailFirst tailSecond

theorem boot_trace_owner_correspondence (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    (ownerIds (trace initial events).core.owned).Nodup ∧
      ownerIds (trace initial events).core.owned ⊆ tableIds (trace initial events).core.broker ∧
      tableIds (trace initial events).core.broker ⊆ ownerIds (trace initial events).core.owned := by
  have reserve := boot_trace_reserve binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted
  exact ⟨reserve.journal_plan.owner_nodup,reserve.registered,reserve.journal_plan.table_covered⟩

theorem boot_trace_usage_and_pending (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    let current := (trace initial events).core
    recordCount current.broker + (pendingReservation current).records ≤ current.broker.budget.records ∧
    retainedPayloadBytes current.broker + (pendingReservation current).bytes ≤ current.broker.budget.retainedPayloadBytes ∧
    current.broker.table.length + (pendingReservation current).entries ≤ current.broker.budget.entries :=
  actual_usage_and_pending _ (boot_trace_reserve binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted)

/-- Checked attempted batch BEFORE publication success; semantic eligibility is
separate from capacity. No desired room premise is accepted from a port. -/
theorem boot_accepted_attempt_no_resource (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (f : Flight) (reply : Accepted) (pending : (trace initial events).core.flight = some f)
    (domain : f.token.purpose = .input ∨ f.token.purpose = .delivery ∨ f.token.purpose = .drainObserver)
    (checked : commandsOK (trace initial events).core f reply.commands = true)
    (fresh : ((origins (trace initial events).core reply.presentation reply.commands).all
      fun id => (lookup (trace initial events).core.broker id).isNone) = true) :
    NoResourceTrace (trace initial events).core.broker
      (batchActions (trace initial events).core reply.presentation reply.commands ++ deliveryActions f.delivery reply.appCommit) := by
  have reserve := boot_trace_reserve binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted
  exact accepted_batch_no_limit _ reply.presentation reply.commands f reply.appCommit reserve.journal_plan reserve.registered
    (checked_fresh _ _ fresh) checked (pending_grant_headroom _ f reserve pending domain)

theorem boot_existing_lifecycle_no_resource (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (action : Action) (stable : NoPayloadChange action) :
    (LakeportSession.step (trace initial events).core.broker action).error ≠ some LakeportSession.Error.resourceLimit := by
  have reserve := boot_trace_reserve binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted
  exact resource_plan_no_limit _ _ action reserve.journal_plan (non_payload_granted _ action stable)

theorem boot_completion_no_resource (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (id : OriginId) (payload : Payload) (owner : Owned)
    (selected : (trace initial events).core.owned.find? (fun o => o.origin == id) = some owner)
    (bounded : payloadBytes payload ≤ owner.grant.maxCompletionBytes) :
    (complete (trace initial events).core.broker id payload).error ≠ some LakeportSession.Error.resourceLimit := by
  have reserve := boot_trace_reserve binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted
  exact resource_plan_no_limit _ _ (.complete id payload) reserve.journal_plan
    (completion_action_granted _ owner id payload selected bounded (.complete id payload) List.mem_cons_self)

end LakeportSession.Supervisor.Driver
