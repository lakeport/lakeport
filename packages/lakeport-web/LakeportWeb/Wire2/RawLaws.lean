import LakeportWeb.Wire2.Reply2
namespace Lakeport.Web.Wire2.RawLaws
open Wire.Raw

theorem member_le_sum (values : List Nat) (value : Nat) (member : value ∈ values) : value ≤ values.sum := by
  induction values with
  | nil => contradiction
  | cons head tail ih =>
      rcases List.mem_cons.mp member with same | member
      · subst value; simp
      · have bound := ih member
        simp only [List.sum_cons]
        omega

theorem sum_lower_bound (values : List α) (cost : α → Nat) (floor : Nat)
    (one : ∀ value ∈ values, floor ≤ cost value) : floor * values.length ≤ (values.map cost).sum := by
  induction values with
  | nil => simp
  | cons value values ih =>
      have first := one value (by simp)
      have rest := ih (fun item member => one item (by simp [member]))
      simp only [List.length_cons,List.map_cons,List.sum_cons,Nat.mul_succ]
      omega

theorem record_size_eq (record : Record) :
    recordSize record = 16 + 4 * record.numbers.length + (record.texts.map textSize).sum + payloadSize record.payload := by
  simp only [recordSize,List.sum_eq_foldl]

theorem frame_size_eq (frame : Frame) :
    Wire.Raw.frameSize frame = 16 + (frame.records.map recordSize).sum := by
  simp only [Wire.Raw.frameSize,List.sum_eq_foldl]

theorem record_member_bound (frame : Frame) (record : Record) (member : record ∈ frame.records) :
    recordSize record ≤ Wire.Raw.frameSize frame := by
  have bound := member_le_sum (frame.records.map recordSize) (recordSize record) (List.mem_map.mpr ⟨record,member,rfl⟩)
  rw [frame_size_eq]
  omega

/-- The inherited Raw per-count checks follow from its complete byte ceiling.
    This is a mathematical encoder fact, not an allocation/stack guarantee. -/
theorem frame_encodable_of_size (frame : Frame) (fit : Wire.Raw.frameSize frame ≤ maxBytes)
    (admitted : ∀ r ∈ frame.records, payloadAdmitted r.payload) :
    Wire.Raw.encodable frame = true := by
  have global : Wire.Raw.frameSize frame ≤ 2^31-1 := fit
  have count := sum_lower_bound frame.records recordSize 12 (fun record _ => by
    rw [record_size_eq]
    omega)
  have total := frame_size_eq frame
  simp only [Wire.Raw.encodable,Bool.and_eq_true,decide_eq_true_eq]
  constructor
  · constructor
    · change frame.records.length ≤ 2^32-1
      omega
    · exact fit
  · apply List.all_eq_true.mpr
    intro record member
    have bound := record_member_bound frame record member
    have size := record_size_eq record
    have textCount := sum_lower_bound record.texts textSize 4 (fun text _ => by simp [textSize])
    simp only [Bool.and_eq_true,decide_eq_true_eq]
    refine ⟨?_, admitted record member⟩
    constructor
    · constructor
      · change record.numbers.length ≤ 2^32-1
        omega
      · change record.texts.length ≤ 2^32-1
        omega
    · apply List.all_eq_true.mpr
      intro text member
      have textBound := member_le_sum (record.texts.map textSize) (textSize text) (List.mem_map.mpr ⟨text,member,rfl⟩)
      simp only [decide_eq_true_eq]
      change text.utf8ByteSize ≤ 2^32-1
      rw [show textSize text = 4 + text.utf8ByteSize by rfl] at textBound
      omega

/-- Original payload-free domain retains size-only productivity. -/
theorem frame_encodable_of_size_payloadFree (frame : Frame)
    (fit : Wire.Raw.frameSize frame ≤ maxBytes)
    (free : ∀ r ∈ frame.records, r.payload = none) : Wire.Raw.encodable frame = true := by
  apply frame_encodable_of_size frame fit
  intro r member
  rw [free r member]
  trivial

theorem packed_size_bound (fixed length : Nat) : length ≤ Reply2.Structural.packedRecordSize fixed length := by
  unfold Reply2.Structural.packedRecordSize Reply2.Structural.packedWords
  omega
end Lakeport.Web.Wire2.RawLaws
