import LakeportSession.Supervisor.DriverGrantJournal
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety

theorem matching_nonrebuild_unpaused (s : Supervisor.State) (token : Token) (health : LocalPausedInv s)
    (correlated : matching s token = true) (purpose : token.purpose ≠ .rebuild) : paused s = false := by
  cases phase : paused s with
  | false => rfl
  | true =>
    obtain ⟨reload,cut,buffer,present,found,patch,candidate,old,owner,art,grants,copying,awaiting,barrier,pending⟩ := health phase
    cases flight : s.flight with
    | none => simp only [matching,flight,Option.any_none,Bool.false_and,Bool.false_eq_true] at correlated
    | some stored =>
      simp only [matching,flight,Option.any_some,Bool.and_eq_true,beq_iff_eq] at correlated
      have same := (pending stored flight).2
      rw [correlated.1] at same
      exact False.elim (purpose same)

theorem offer_core_grant_certificate (s : Supervisor.State) (candidate : Candidate) (old : GrantCertificate s) :
    GrantCertificate (offerCore s candidate).state := by
  unfold offerCore
  repeat' first | exact old | split | dsimp only
  refine certificate_unpaused_frame s _ old ?_ ?_ ?_ ?_ ?_ ?_
  all_goals first | rfl | (solve | cases phase : paused s <;> simp_all)

theorem cut_core_grant_certificate (s : Supervisor.State) (old : GrantCertificate s) :
    GrantCertificate (cutCore s).state := by
  unfold cutCore
  repeat' first | exact old | split | dsimp only
  refine certificate_unpaused_frame s _ old ?_ ?_ ?_ ?_ ?_ ?_
  all_goals first | rfl | (solve | simp_all [paused])

theorem checkpoint_core_grant_certificate (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint)
    (health : LocalPausedInv s) (old : GrantCertificate s) :
    GrantCertificate (checkpointCore s token checkpoint).state := by
  have source : matching s token = true → token.purpose = .checkpoint → paused s = false := by
    intro correlated purpose
    apply matching_nonrebuild_unpaused s token health correlated
    rw [purpose]
    intro impossible
    cases impossible
  unfold checkpointCore
  repeat' first
    | exact old
    | (solve | apply candidate_fault_grant_certificate s _ old; apply source <;> simp_all)
    | split
    | dsimp only
  refine certificate_unpaused_frame s _ old ?_ ?_ ?_ ?_ ?_ ?_
  all_goals first | rfl | (solve | apply source <;> simp_all)

theorem ack_core_grant_certificate (s : Supervisor.State) (pub : Publication) (old : GrantCertificate s) :
    GrantCertificate (ackCore s pub).state := by
  unfold ackCore
  split
  · exact old
  · exact begin_grant_certificate s _ _ _ old

theorem presentation_failure_core_grant_certificate (s : Supervisor.State) (pub : Publication)
    (old : GrantCertificate s) (registered : ownerIds s.owned ⊆ tableIds s.broker) :
    GrantCertificate (presentationFailedCore s pub).state := by
  unfold presentationFailedCore
  repeat' first | exact old | exact fault_grant_certificate s old registered | exact begin_grant_certificate s _ _ _ old | split | dsimp only
end LakeportSession.Supervisor.Driver
