import LakeportWeb.Wire2.ModelReject
import LakeportWeb.Wire2.RejectX
namespace Lakeport.Web.Wire2.Model
open Lakeport

def appRejectX (reason : Session2.Reject Producer.Refusal Producer.CommandBytes.EncodeError Session2.App.InboundError) :
    Except Error RejectX.Reason := (appReject reason).map RejectX.Reason.base

theorem appRejectX_base (reason : Session2.Reject Producer.Refusal Producer.CommandBytes.EncodeError Session2.App.InboundError)
    (wire : RejectX.Reason) (done : appRejectX reason = .ok wire) :
    ∃ base, wire = .base base ∧ appReject reason = .ok base := by
  cases projected : appReject reason with
  | error error => simp [appRejectX,projected,Except.map] at done
  | ok base =>
      simp only [appRejectX,projected,Except.map,Except.ok.injEq] at done
      exact ⟨base,done.symm,rfl⟩

theorem appRejectX_not_legacyInbound
    (reason : Session2.Reject Producer.Refusal Producer.CommandBytes.EncodeError Session2.App.InboundError)
    (legacy : RejectX.LegacyInbound) : appRejectX reason ≠ .ok (.legacyInbound legacy) := by
  intro done
  obtain ⟨base,impossible,_⟩ := appRejectX_base reason (.legacyInbound legacy) done
  contradiction

theorem appRejectX_old_reader
    (reason : Session2.Reject Producer.Refusal Producer.CommandBytes.EncodeError Session2.App.InboundError)
    (wire : RejectX.Reason) (bytes : Wire.Raw.Bytes)
    (projected : appRejectX reason = .ok wire) (encoded : RejectX.encode wire = .ok bytes) :
    ∃ base, wire = .base base ∧ Reject.decode bytes = .ok base := by
  obtain ⟨base,equal,_⟩ := appRejectX_base reason wire projected
  subst wire
  rw [RejectX.base_encode] at encoded
  exact ⟨base,rfl,Reject.decode_encode base bytes encoded⟩
end Lakeport.Web.Wire2.Model
