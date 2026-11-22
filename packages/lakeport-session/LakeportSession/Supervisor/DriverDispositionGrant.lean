import LakeportSession.Supervisor.DriverReservationGuarantees
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation

/-- Executable disposition admission plus retained owner uniqueness determines
current candidate authority for every open origin that is not orphaned.
This helper does not assume or establish historical validation admission. -/
theorem disposition_grant_member (s : Supervisor.State) (candidate : Candidate)
    (ds : List Disposition) (owner : Owned)
    (checked : dispositionsOK s candidate ds = true)
    (unique : (ownerIds s.owned).Nodup) (retained : owner ∈ s.owned)
    (opened : owner.origin ∈ openOrigins s)
    (notOrphan : Disposition.orphan owner.origin ∉ ds) :
    owner.grant ∈ candidate.grants := by
  simp only [dispositionsOK,Bool.and_eq_true] at checked
  have coverage := checked.1
  have count := List.all_eq_true.mp coverage.2 owner.origin opened
  have legal := List.all_eq_true.mp checked.2
  cases filtered : ds.filter (fun d => d.origin == owner.origin) with
  | nil => simp only [filtered,List.length_nil] at count; contradiction
  | cons d rest =>
    have member : d ∈ ds ∧ (d.origin == owner.origin) = true :=
      List.mem_filter.mp (by rw [filtered]; exact List.mem_cons_self)
    have same : d.origin = owner.origin := beq_iff_eq.mp member.2
    have admitted := legal d member.1
    cases d with
    | orphan id =>
      simp only [Disposition.origin] at same
      subst id
      exact False.elim (notOrphan member.1)
    | rebind id grant =>
      simp only [Disposition.origin] at same
      simp only [Bool.and_eq_true] at admitted
      have requirements := admitted
      obtain ⟨other, stored, binding⟩ := List.any_eq_true.mp requirements.2
      simp only [Bool.and_eq_true] at binding
      have identity := binding
      have origin : other.origin = owner.origin := (beq_iff_eq.mp identity.1).trans same
      have equality := owner_origin_unique s.owned unique other owner stored retained origin
      have granted : other.grant = grant := beq_iff_eq.mp identity.2
      rw [equality] at granted
      rw [granted]
      exact List.contains_iff_mem.mp requirements.1

end LakeportSession.Supervisor.Driver
