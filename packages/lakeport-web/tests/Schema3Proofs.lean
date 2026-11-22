import LakeportWeb.Element.Structural
import LakeportDataCodec.Signatures
open Lakeport.Signals Lakeport.Web.ElementWire
namespace Schema3Proofs
theorem codeDepth_eq (c : DataCode) : Sequence.codeDepth c = Lakeport.DataCodec.codeDepth c := by
  induction c <;> simp_all [Sequence.codeDepth, Lakeport.DataCodec.codeDepth]
theorem termDepth_eq (t : Term) : Sequence.termDepth t = Lakeport.DataCodec.termDepth t := by
  induction t <;> simp_all [Sequence.termDepth, Lakeport.DataCodec.termDepth, codeDepth_eq]
theorem actual_depth_bound (put : α → Term) (xs : List α) :
    Lakeport.DataCodec.termDepth (Sequence.putSeq put xs) ≤
      Sequence.maxElementDepth put xs + 2 * Sequence.ceilLog2 (max 1 xs.length) + 2 := by
  rw [← termDepth_eq]
  exact Sequence.seq_depth_bound_max put xs
#print axioms Structural.inverseNativeValue
#print axioms Structural.inverseNativeArray
#print axioms Structural.inverseNativeObject
#print axioms Structural.props_roundtrip
#print axioms Structural.parseProps_exact
#print axioms Structural.event_roundtrip
#print axioms Structural.parseEvent_exact
#print axioms Structural.valueWrite_roundtrip
#print axioms Structural.valueWrite_exact
#print axioms actual_depth_bound
end Schema3Proofs
