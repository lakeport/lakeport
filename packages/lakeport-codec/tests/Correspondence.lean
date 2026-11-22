import LakeportCodec
import LakeportCounter
namespace Lakeport.Codec.Extraction
-- Scratch-only import of the pinned, unmodified source; never a library dependency.
theorem go_source (n fuel : Nat) (acc : ByteArray) :
    Lakeport.Codec.natLE.go n fuel acc = LakeportCounter.natLE.go n fuel acc := by
  induction fuel generalizing n acc with
  | zero => cases n <;> rfl
  | succ fuel ih =>
    cases n with
    | zero => rfl
    | succ n => simpa only [Lakeport.Codec.natLE.go, LakeportCounter.natLE.go] using (ih ((n + 1) / 256) (acc.push ((n + 1) % 256).toUInt8))

theorem natLE_source (n : Nat) : Lakeport.Codec.natLE n = LakeportCounter.natLE n := by
  exact go_source n _ _

theorem u32_source (b : ByteArray) (n : Nat) :
    Lakeport.Codec.Internal.pushU32 b n = LakeportCounter.pushU32 b n := rfl

theorem append_source (b : ByteArray) (n : Nat) (h : n < 2 ^ 32) :
    Lakeport.Codec.appendU32 b n = .ok (LakeportCounter.pushU32 b n) := by
  simp [Lakeport.Codec.appendU32, h, u32_source]
#print axioms go_source
#print axioms natLE_source
#print axioms u32_source
#print axioms append_source
end Lakeport.Codec.Extraction
