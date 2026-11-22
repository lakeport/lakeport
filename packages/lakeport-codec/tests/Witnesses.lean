import LakeportCodec
open Lakeport.Codec
example : decodeNat (natLE (2^80+1)) = 2^80+1 := by rfl
example : (natLE 0).size = 0 := by rfl
example : (natLE 65536).data = #[0,0,1] := by rfl
example : Canonical (natLE 65536) := by unfold Canonical; decide
example : readU32Checked ByteArray.empty 0 = .error .outOfBounds := by rfl
example : readU32Checked (ByteArray.empty.push 1 |>.push 2 |>.push 3) 0 = .error .outOfBounds := by rfl
example : readU32Checked (ByteArray.empty.push 1 |>.push 2 |>.push 3 |>.push 4) 1 = .error .outOfBounds := by rfl
example : readU32Checked ByteArray.empty (2^80) = .error .outOfBounds := by rfl
example : appendU32 ByteArray.empty (2^32) = .error .outOfRange := by rfl
example : (appendU32 (ByteArray.empty.push 99) (2^32-1)).bind
    (fun b => readU32Checked b 1) = .ok (2^32-1) := by rfl
example : (appendU32 ByteArray.empty 65536).bind
    (fun b => readU32Checked b 0) = .ok 65536 := by rfl
