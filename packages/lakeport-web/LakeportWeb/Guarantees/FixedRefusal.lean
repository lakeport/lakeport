import LakeportWeb.Wire2.ModelRejectX
import LakeportWeb.Wire.Failure
import LakeportWeb.Entry2.Types
import LakeportWeb.Wire2.ModelRejectLaws
namespace Lakeport.Web.Guarantees.FixedRefusal
open Wire2
/-- Computed from the current representation, replacing the retired 92-byte interface. -/
def minimumCap : Nat := Wire.Raw.frameSize (RejectX.frame (.base (.capacity 0 0)))
theorem minimumCap_eq : minimumCap = 56 := RejectX.frame_size _
/-- Every current refusal is productive, exact-sized and decodes without any caller premise. -/
theorem total (reason : RejectX.Reason) :
    RejectX.encode reason = .ok (Entry2.fixedBytes reason) ∧
    RejectX.decode (Entry2.fixedBytes reason) = .ok reason ∧
    (Entry2.fixedBytes reason).length = minimumCap := by
  have encoded := RejectX.encode_productive reason
  refine ⟨encoded, RejectX.decode_encode reason _ encoded, ?_⟩
  rw [minimumCap_eq]
  exact RejectX.encode_size_exact reason _ encoded
/-- The same computed threshold suffices universally; no new caller safety premise. -/
theorem fits (reason : RejectX.Reason) (cap : Nat) (enough : minimumCap ≤ cap) :
    (Entry2.fixedBytes reason).length ≤ cap := by
  rw [(total reason).2.2]
  exact enough
/-- Every smaller cap is insufficient, for every refusal. -/
theorem insufficient (reason : RejectX.Reason) (cap : Nat) (small : cap < minimumCap) :
    cap < (Entry2.fixedBytes reason).length := by
  rw [(total reason).2.2]
  exact small
/-- Definitionally the actual source type, not a parallel model. -/
abbrev SourceFailure := Wire.Reply.Failure

def translate : SourceFailure → RejectX.Reason
  | .transport reason => .base (.transport (Model.transport reason))
  | .resource reason => .base (.resource (Model.resource reason))
  | .replyTooLarge => .base (.capacity 0 0)

def recover : RejectX.Reason → Option SourceFailure
  | .base (.transport reason) => some (.transport (Model.wideTransport reason))
  | .base (.resource reason) => some (.resource (Model.wideResource reason))
  | .base (.capacity 0 0) => some .replyTooLarge
  | _ => none

theorem source_roundtrip (failure : SourceFailure) : recover (translate failure) = some failure := by
  cases failure <;> simp [recover,translate,Model.wide_transport,Model.wide_resource]

theorem source_injective (left right : SourceFailure) (same : translate left = translate right) : left = right := by
  have h := congrArg recover same
  simpa only [source_roundtrip,Option.some.injEq] using h

/-- All original failures retain productivity, exact size and reason fidelity with no hypotheses. -/
theorem source_total (failure : SourceFailure) :
    RejectX.encode (translate failure) = .ok (Entry2.fixedBytes (translate failure)) ∧
    RejectX.decode (Entry2.fixedBytes (translate failure)) = .ok (translate failure) ∧
    (Entry2.fixedBytes (translate failure)).length = minimumCap := total _
/-- Exact linkage to the extracted declaration. -/
theorem source_type : SourceFailure = Wire.Reply.Failure := rfl

/-- Surjectivity onto the represented source image, paired with source_injective. -/
theorem image_bijection (wire : RejectX.Reason) :
    (∃ failure : Wire.Reply.Failure, translate failure = wire) ↔
    (∃ failure : Wire.Reply.Failure, recover wire = some failure ∧ translate failure = wire) := by
  constructor
  · rintro ⟨failure, rfl⟩
    exact ⟨failure, source_roundtrip failure, rfl⟩
  · rintro ⟨failure, _, same⟩
    exact ⟨failure, same⟩

/-- The actual current semantic rejection corresponding to each old reason.
Capacity zeroes are a sentinel for unmeasured legacy replyTooLarge, not measurements. -/
def modelFailure : Wire.Reply.Failure → Session2.Reject Producer.Refusal
    Producer.CommandBytes.EncodeError Session2.App.InboundError
  | .transport reason => .transport reason
  | .resource reason => .resource reason
  | .replyTooLarge => .capacity 0 0

theorem actual_model_mapping (failure : Wire.Reply.Failure) :
    Model.appRejectX (modelFailure failure) = .ok (translate failure) := by
  cases failure <;> rfl

theorem source_frame_size (failure : Wire.Reply.Failure) :
    Wire.Raw.frameSize (RejectX.frame (translate failure)) = minimumCap := by
  rw [minimumCap_eq]
  exact RejectX.frame_size _

theorem source_exact56 (failure : Wire.Reply.Failure) :
    (Entry2.fixedBytes (translate failure)).length = 56 := by
  rw [(source_total failure).2.2, minimumCap_eq]

theorem source_decode_recover (failure : Wire.Reply.Failure) :
    (RejectX.decode (Entry2.fixedBytes (translate failure))).toOption.bind recover = some failure := by
  rw [(source_total failure).2.1]
  exact source_roundtrip failure
theorem source_size (failure : Wire.Reply.Failure) (bytes : Wire.Raw.Bytes)
    (encoded : RejectX.encode (translate failure) = .ok bytes) :
    bytes.length = minimumCap := by
  have same := (source_total failure).1
  rw [encoded] at same
  cases same
  exact (source_total failure).2.2

/-- Computed successor interface of cap92; no extra fits hypothesis. -/
theorem source_minimum_fits (failure : Wire.Reply.Failure) :
    (Entry2.fixedBytes (translate failure)).length ≤ minimumCap := by
  rw [(source_total failure).2.2]
  exact Nat.le_refl _

/-- Computed predecessor interface of cap91; literal 91 is sufficient today. -/
theorem source_predecessor_insufficient (failure : Wire.Reply.Failure) :
    minimumCap - 1 < (Entry2.fixedBytes (translate failure)).length := by
  rw [(source_total failure).2.2, minimumCap_eq]
  decide
end Lakeport.Web.Guarantees.FixedRefusal
