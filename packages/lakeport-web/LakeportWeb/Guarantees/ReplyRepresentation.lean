import LakeportWeb.Entry2.SemanticLaws
import LakeportWeb.Guarantees.FixedRefusal
import LakeportWeb.ConsumerCodec
namespace Lakeport.Web.Guarantees.ReplyRepresentation
open Lakeport Session2 Wire2 Entry2

/-- The current header adds input consumption/readiness and the raw payload word;
    these are exact representation costs, not weaker caller bounds. -/
theorem header_numbers_length (header : Reply2.Structural.Header) :
    (Reply2.Structural.headerRecord header).numbers.length = 18 := by
  have summaryLength (summary : Option Reply2.Structural.Summary) :
      (Reply2.Structural.summaryNumbers summary).length = 3 := by cases summary <;> rfl
  cases header.outcome <;>
    simp [Reply2.Structural.headerRecord,Reply2.Structural.outcomeCode,summaryLength]

theorem header_record_size (header : Reply2.Structural.Header) :
    Wire.Raw.recordSize (Reply2.Structural.headerRecord header) = 88 := by
  have texts : (Reply2.Structural.headerRecord header).texts = [] := by cases header.outcome <;> rfl
  have payload : (Reply2.Structural.headerRecord header).payload = none := by cases header.outcome <;> rfl
  simp only [Wire.Raw.recordSize,header_numbers_length,texts,payload,Wire.Raw.payloadSize]
  rfl

/-- Ordered operation/command record families remain disjoint in schema three. -/
theorem operation_tag_bound (op : Reply2.Structural.Op) :
    (Reply2.Structural.opRecord op).tag.toNat < 0x2620 := by
  cases op <;> simp [Reply2.Structural.opRecord]

theorem presented_tag_exact (value : Reply2.Structural.Presented) (record : Wire.Raw.Record)
    (done : Reply2.Structural.presentedRecord value = .ok record) : record.tag = 0x2620 :=
  Reply2.Structural.presented_tag value record done

theorem operation_refuses_presented (value : Reply2.Structural.Presented) (record : Wire.Raw.Record)
    (done : Reply2.Structural.presentedRecord value = .ok record) :
    Reply2.Structural.parseOp record = none := by
  have tag := presented_tag_exact value record done
  rcases record with ⟨tagValue,numbers,texts,payload⟩
  change tagValue = 0x2620 at tag
  subst tagValue
  simp [Reply2.Structural.parseOp]

/-- Successful actual entry earns all caps and exact complete-output bounds;
    there is no added caller admission or semantic-safety premise. -/
theorem installed_bounds (adapter : Adapter Meta Ref CE IE)
    (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (raw : Wire.Raw.Bytes) (caps : Caps) (next : Session2.Prepared spec) (output : Outputs)
    (installed : enter adapter spec prior raw caps = .installed next output) :
    allowed caps = true ∧ output.publicBytes.length ≤ caps.publicCap.toNat ∧
      output.heldBytes.length ≤ caps.heldCap.toNat ∧
      ∃ message : Reply2.Message, Reply2.decode output.publicBytes = .ok message ∧
        message.fields.valid = true := by
  have validCaps : allowed caps = true := by
    by_cases valid : allowed caps = true
    · exact valid
    · have invalid : allowed caps = false := by cases h : allowed caps <;> simp_all
      simp [enter,invalid] at installed
  obtain ⟨_,_,_,_,_,_,_,_,publicFit,heldFit,_,_,publicSize,heldSize⟩ :=
    enter_installed_bytes adapter spec prior raw caps next output validCaps installed
  exact ⟨validCaps,by omega,by omega,
    enter_installed_semantic adapter spec prior raw caps next output validCaps installed⟩
end Lakeport.Web.Guarantees.ReplyRepresentation
