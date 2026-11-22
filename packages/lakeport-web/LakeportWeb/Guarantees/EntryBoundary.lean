import LakeportWeb.Entry2.ByteArrayBridgeLaws
import LakeportWeb.Entry2.EnterLaws
import LakeportWeb.Guarantees.FixedRefusal
namespace Lakeport.Web.Guarantees.EntryBoundary
open Entry2 Wire2
variable {D Msg Meta Ref CE IE E F C : Type}
variable (spec : Session2.Spec D Msg Meta Ref CE IE E F C)
variable (prior : Session2.State spec)

theorem preflight : ByteArrayBridge.erase prior (.preflight : Result spec) =
    (prior,(ByteArray.empty,ByteArray.empty)) := rfl

theorem internalFault (fault : Session2.Fault CE) :
    ByteArrayBridge.erase prior (.terminal (.fault fault) : Result spec) =
      (prior,(ByteArray.empty,ByteArray.empty)) := rfl

/-- Universal over actual prepared candidates and both arbitrary output lists. -/
theorem copied (candidate : Session2.Prepared spec) (outputs : Outputs) :
    ByteArrayBridge.erase prior (.installed candidate outputs) =
      (.ready candidate.next,(outputs.publicBytes.toByteArray,outputs.heldBytes.toByteArray)) := rfl

/-- Actual old failure domain; semantic reason mapping, not schema1 byte equality. -/
theorem malformed_source :
    RejectX.decode (fixedBytes (FixedRefusal.translate
      (.transport (.legacy .malformed)))) =
      .ok (FixedRefusal.translate (.transport (.legacy .malformed))) ∧
    (fixedBytes (FixedRefusal.translate (.transport (.legacy .malformed)))).length =
      FixedRefusal.minimumCap := (FixedRefusal.source_total _).2

/-- Canonical old malformed reason represented by the current refusal constructor.
This is not the actual current decode-error branch (which preserves specific errors). -/
theorem malformed_exact_old :
    ByteArrayBridge.erase prior
      (.refused (.transport (.legacy .malformed))
        (FixedRefusal.translate (.transport (.legacy .malformed))) : Result spec) =
      (prior,((fixedBytes (FixedRefusal.translate
        (.transport (.legacy .malformed)))).toByteArray,ByteArray.empty)) := rfl

theorem malformed_size :
    (ByteArrayBridge.erase prior
      (.refused (.transport (.legacy .malformed))
        (FixedRefusal.translate (.transport (.legacy .malformed))) : Result spec)).2.1.size =
      FixedRefusal.minimumCap := by
  simpa only [ByteArrayBridge.erase, Entry2.erase, Result.state, Result.outputs,
    List.size_toByteArray] using (FixedRefusal.source_total
      (.transport (.legacy .malformed))).2.2

variable (adapter : Adapter Meta Ref CE IE) (request : ByteArray) (caps : Caps)

theorem small_preflight (small : caps.publicCap.toNat < FixedRefusal.minimumCap) :
    ByteArrayBridge.enter adapter spec prior request caps =
      (prior,(ByteArray.empty,ByteArray.empty)) := by
  apply ByteArrayBridge.enter_preflight_exact
  rw [FixedRefusal.minimumCap_eq] at small
  simp [allowed, Nat.not_le.mpr small]

theorem large_preflight (large : Wire.Raw.maxBytes < caps.publicCap.toNat) :
    ByteArrayBridge.enter adapter spec prior request caps =
      (prior,(ByteArray.empty,ByteArray.empty)) := by
  apply ByteArrayBridge.enter_preflight_exact
  simp [allowed, Nat.not_le.mpr large]

/-- All actual decode failures, with computed wire reason, no supplied safe witness. -/
theorem decode_error (minimum : FixedRefusal.minimumCap ≤ caps.publicCap.toNat)
    (maximum : caps.publicCap.toNat ≤ Wire.Raw.maxBytes)
    (heldMaximum : caps.heldCap.toNat ≤ Wire.Raw.maxBytes)
    (error : Request2.Error) (failed : Request2.decode request.data.toList = .error error) :
    ∃ wire, Model.requestDecode error = some wire ∧
      ByteArrayBridge.enter adapter spec prior request caps =
        (prior,((fixedBytes (.base (.requestDecode wire))).toByteArray,ByteArray.empty)) ∧
      (fixedBytes (.base (.requestDecode wire))).length = FixedRefusal.minimumCap := by
  have valid : allowed caps = true := by
    rw [FixedRefusal.minimumCap_eq] at minimum
    simp [allowed,minimum,maximum,heldMaximum]
  obtain ⟨wire,mapped,actual,_,_⟩ := enter_decode_error adapter spec prior _ caps error valid failed
  refine ⟨wire,mapped,?_,(FixedRefusal.total _).2.2⟩
  unfold ByteArrayBridge.enter
  rw [actual]
  rfl

theorem decoded (minimum : FixedRefusal.minimumCap ≤ caps.publicCap.toNat)
    (maximum : caps.publicCap.toNat ≤ Wire.Raw.maxBytes)
    (heldMaximum : caps.heldCap.toNat ≤ Wire.Raw.maxBytes)
    (message : Request2.Request) (decodedRaw : Request2.decode request.data.toList = .ok message) :
    ByteArrayBridge.enter adapter spec prior request caps =
      ByteArrayBridge.erase prior (finish adapter spec (Model.request message)
        (Session2.prepare spec prior (Model.request message)) caps) := by
  have valid : allowed caps = true := by
    rw [FixedRefusal.minimumCap_eq] at minimum
    simp [allowed,minimum,maximum,heldMaximum]
  unfold ByteArrayBridge.enter
  rw [enter_decoded adapter spec prior _ caps message valid decodedRaw]

/-- Concrete domain mismatch: old cap 91 preflight is admitted by the current gate. -/
theorem old91_current_admitted : allowed ⟨91,0⟩ = true := by decide

/-- The complete source constructor domain: no reachability or application premise.
Every Ready value and every independent field are admitted by Prepared. -/
theorem installed_constructor_domain (next : Session2.Ready spec)
    (outcome : Lakeport.Host.Renderer.Machine.Outcome) (ops : List Lakeport.Host.Op)
    (presented : List Session2.CommandImage) (app : Option Meta)
    (consumed : Bool) (seq : Nat) (readiness : ProducerNeutral.Readiness)
    (snapshot : Option Session2.Snapshot) (outputs : Outputs) :
    ByteArrayBridge.erase prior (.installed
      ⟨next,outcome,ops,presented,app,consumed,seq,readiness,snapshot⟩ outputs) =
      (.ready next,(outputs.publicBytes.toByteArray,outputs.heldBytes.toByteArray)) := rfl

/-- Installation cannot construct a Pending state, even for arbitrary candidates.
This is a representation restriction, not an arbitrary-state correspondence claim. -/
theorem installed_never_pending (candidate : Session2.Prepared spec) (outputs : Outputs)
    (pending : Session2.Pending spec) :
    (ByteArrayBridge.erase prior (.installed candidate outputs)).1 ≠ .pending pending := by
  intro impossible
  cases impossible

/-- Exact inverse on every decoder-reason constructor, independently of reachability. -/
def decoderReason : Reject.RequestDecode → Request2.Error
  | .rawTooLarge => .raw .tooLarge | .rawTruncated => .raw .truncated
  | .rawBadMagic => .raw .badMagic | .rawBadVersion => .raw .badVersion
  | .rawMalformedUTF8 => .raw .malformedUTF8 | .rawTrailingBytes => .raw .trailingBytes
  | .rawMalformedPayload => .raw .malformedPayload | .rawImpossibleCount => .raw .impossibleCount
  | .invalidSchema => .invalidSchema | .invalidRecord => .invalidRecord
  | .invalidKind => .invalidKind | .invalidOrigin => .invalidOrigin
  | .reservedWord => .reservedWord | .packWrongCount => .pack .wrongCount
  | .packNonzeroPadding => .pack .nonzeroPadding

theorem decoderReason_roundtrip (wire : Reject.RequestDecode) :
    Model.requestDecode (decoderReason wire) = some wire := by cases wire <;> rfl

theorem decoderReason_exact (error : Request2.Error) (wire : Reject.RequestDecode)
    (mapped : Model.requestDecode error = some wire) : decoderReason wire = error := by
  cases error with
  | raw error => cases error <;> cases mapped <;> rfl
  | pack error => cases error <;> cases mapped <;> rfl
  | invalidSchema | invalidRecord | invalidKind | invalidOrigin | reservedWord =>
    cases mapped; rfl

/-- Forget the diagnostic detail while retaining the semantic decode-failure class.
All wire decoder reasons inhabit this class; none is an encoder success. -/
def decoderClass (_ : Reject.RequestDecode) : Lakeport.Host.Renderer.Machine.TransportReject :=
  .legacy .malformed

theorem decode_error_class (error : Request2.Error)
    (failed : Request2.decode request.data.toList = .error error) :
    ∃ wire, Model.requestDecode error = some wire ∧
      decoderClass wire = .legacy .malformed := by
  obtain ⟨wire,mapped⟩ := Model.requestDecode_total_on_decode_error _ error failed
  exact ⟨wire,mapped,rfl⟩

/-- Precise reason recovery on the entire actual decoder image, without a caller
validity premise. Pack.outOfRange is excluded by decoder execution itself. -/
theorem decode_reason_fidelity (error : Request2.Error)
    (failed : Request2.decode request.data.toList = .error error) :
    ∃ wire, Model.requestDecode error = some wire ∧ decoderReason wire = error ∧
      RejectX.decode (fixedBytes (.base (.requestDecode wire))) =
        .ok (.base (.requestDecode wire)) := by
  obtain ⟨wire,mapped⟩ := Model.requestDecode_total_on_decode_error _ error failed
  exact ⟨wire,mapped,decoderReason_exact error wire mapped,(FixedRefusal.total _).2.1⟩

/-- All actual decoder failures retain their precise reason and entire prior state.
The classification projection is coarser than wire equality. -/
theorem decode_error_semantics
    (minimum : FixedRefusal.minimumCap ≤ caps.publicCap.toNat)
    (maximum : caps.publicCap.toNat ≤ Wire.Raw.maxBytes)
    (heldMaximum : caps.heldCap.toNat ≤ Wire.Raw.maxBytes)
    (error : Request2.Error) (failed : Request2.decode request.data.toList = .error error) :
    ∃ wire, Model.requestDecode error = some wire ∧
      decoderClass wire = .legacy .malformed ∧
      ByteArrayBridge.enter adapter spec prior request caps =
        (prior,((fixedBytes (.base (.requestDecode wire))).toByteArray,ByteArray.empty)) ∧
      RejectX.decode (fixedBytes (.base (.requestDecode wire))) =
        .ok (.base (.requestDecode wire)) := by
  obtain ⟨wire,mapped,actual,_⟩ := decode_error spec prior adapter request caps
    minimum maximum heldMaximum error failed
  exact ⟨wire,mapped,rfl,actual,(FixedRefusal.total _).2.1⟩

/-- Decoded entry uses the actual computed Session2 verdict and step, universally
across specifications, prior states and requests, rather than a sample app. -/
theorem decoded_session_postcondition
    (minimum : FixedRefusal.minimumCap ≤ caps.publicCap.toNat)
    (maximum : caps.publicCap.toNat ≤ Wire.Raw.maxBytes)
    (heldMaximum : caps.heldCap.toNat ≤ Wire.Raw.maxBytes)
    (message : Request2.Request) (decodedRaw : Request2.decode request.data.toList = .ok message) :
    Result.core prior (Entry2.enter adapter spec prior request.data.toList caps) =
      (Result.verdict (Entry2.enter adapter spec prior request.data.toList caps)).map
        (Session2.step spec prior (Model.request message)) := by
  apply enter_decoded_computed_step adapter spec prior _ caps message _ decodedRaw
  rw [FixedRefusal.minimumCap_eq] at minimum
  simp [allowed,minimum,maximum,heldMaximum]

/-- Single reservation instantiation of the actual two-output entry. No separate
held-cap premise and no compatibility runtime are introduced. -/
theorem decoded_single_reservation (cap : UInt32)
    (minimum : FixedRefusal.minimumCap ≤ cap.toNat)
    (maximum : cap.toNat ≤ Wire.Raw.maxBytes)
    (message : Request2.Request) (decodedRaw : Request2.decode request.data.toList = .ok message) :
    ByteArrayBridge.enter adapter spec prior request ⟨cap,cap⟩ =
      ByteArrayBridge.erase prior (finish adapter spec (Model.request message)
        (Session2.prepare spec prior (Model.request message)) ⟨cap,cap⟩) :=
  decoded spec prior adapter request ⟨cap,cap⟩ minimum maximum maximum message decodedRaw

end Lakeport.Web.Guarantees.EntryBoundary
