import LakeportSession.Supervisor.DriverGrantFinish
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety

theorem begin_admitted_unpaused (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant)
    (admitted : ¬(beginCall s purpose bytes grant).error.isSome = true) :
    paused s = false ∧ paused (beginCall s purpose bytes grant).state = false := by
  have source : paused s = false := by
    cases phase : paused s with
    | false => rfl
    | true => simp [beginCall,phase,reject] at admitted
  have frame : paused (beginCall s purpose bytes grant).state = paused s := by
    unfold beginCall
    repeat' first | rfl | split | dsimp only
  exact ⟨source,frame.trans source⟩

theorem invalidate_begin_grant_certificate (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant)
    (old : GrantCertificate s) (admitted : ¬(beginCall s purpose bytes grant).error.isSome = true) :
    GrantCertificate (invalidateCut (beginCall s purpose bytes grant).state) :=
  invalidate_grant_certificate _ (begin_grant_certificate s purpose bytes grant old)
    (begin_admitted_unpaused s purpose bytes grant admitted).2

theorem delivery_core_grant_certificate (s : Supervisor.State) (id : OriginId) (old : GrantCertificate s) :
    GrantCertificate (deliveryCore s id).state := by
  unfold deliveryCore
  repeat' first | exact old | exact begin_grant_certificate s _ _ _ old | split | dsimp only
  rename_i owner payload stored completed absent admitted
  have started := begin_grant_certificate s .delivery payload.body owner.grant old
  have unpaused := (begin_admitted_unpaused s .delivery payload.body owner.grant admitted).2
  apply invalidate_grant_certificate
  · refine certificate_frame (beginCall s .delivery payload.body owner.grant).state _ started ?_ ?_ ?_ ?_
    all_goals first | rfl | exact retained_grants_frame _ _ rfl rfl rfl
  · exact unpaused

theorem foreign_flight_unpaused (s : Supervisor.State) (token : Token) (health : LocalPausedInv s)
    (notCorrelated : ¬(paused s && matching s token) = true)
    (retained : (s.flight.any fun flight => flight.token == token) = true) : paused s = false := by
  cases phase : paused s with
  | false => rfl
  | true =>
    obtain ⟨reload,cut,buffer,present,found,patch,candidate,old,owner,art,grants,copying,awaiting,barrier,pending⟩ := health phase
    cases stored : s.flight with
    | none => simp only [stored,Option.any_none,Bool.false_eq_true] at retained
    | some flight =>
      simp only [stored,Option.any_some,beq_iff_eq] at retained
      have binding := (pending flight stored).1
      have correlated : matching s token = true := by
        simp only [matching,stored,Option.any_some,retained,beq_self_eq_true,Bool.true_and]
        rw [←retained]
        exact beq_iff_eq.mpr binding
      simp only [phase,correlated,Bool.and_self] at notCorrelated
      exact False.elim (notCorrelated True.intro)
end LakeportSession.Supervisor.Driver
