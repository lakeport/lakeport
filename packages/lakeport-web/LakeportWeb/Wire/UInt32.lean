module
public import Init.Data.UInt.Lemmas
import Init.Omega

namespace Lakeport.Web.Wire.Raw

public abbrev Bytes := List UInt8

public def put32 (x : UInt32) : Bytes :=
  [x.toNat.toUInt8, (x.toNat / 256).toUInt8,
   (x.toNat / 65536).toUInt8, (x.toNat / 16777216).toUInt8]

public def word32 (a b c d : UInt8) : UInt32 :=
  (a.toNat + 256 * b.toNat + 65536 * c.toNat + 16777216 * d.toNat).toUInt32

public def read32 : Bytes → Option (UInt32 × Bytes)
  | a :: b :: c :: d :: rest => some (word32 a b c d, rest)
  | _ => none

public theorem read32_put32 (x : UInt32) (tail : Bytes) :
    read32 (put32 x ++ tail) = some (x, tail) := by
  simp only [put32, List.cons_append, List.nil_append, read32, Option.some.injEq,
    Prod.mk.injEq, and_true]
  unfold word32
  apply UInt32.toNat_inj.mp
  simp only [Nat.toUInt32, UInt32.toNat_ofNat', UInt8.toNat_ofNat']
  have hx := UInt32.toNat_lt x
  omega

public theorem put32_read32 (a b c d : UInt8) :
    put32 (word32 a b c d) = [a, b, c, d] := by
  simp only [put32, word32, List.cons.injEq]
  have ha := UInt8.toNat_lt a
  have hb := UInt8.toNat_lt b
  have hc := UInt8.toNat_lt c
  have hd := UInt8.toNat_lt d
  simp only [Nat.toUInt32, UInt32.toNat_ofNat', Nat.toUInt8,
    UInt8.toNat_ofNat']
  refine ⟨?_, ?_, ?_, ?_, trivial⟩ <;>
    apply UInt8.toNat_inj.mp <;>
    simp only [UInt8.toNat_ofNat'] <;> omega

public theorem read32_exact (bs : Bytes) (x : UInt32) (rest : Bytes)
    (h : read32 bs = some (x, rest)) : bs = put32 x ++ rest := by
  cases bs with
  | nil => simp [read32] at h
  | cons a as =>
    cases as with
    | nil => simp [read32] at h
    | cons b bs =>
      cases bs with
      | nil => simp [read32] at h
      | cons c cs =>
        cases cs with
        | nil => simp [read32] at h
        | cons d rest' =>
          simp only [read32, Option.some.injEq, Prod.mk.injEq] at h
          rcases h with ⟨rfl, rfl⟩
          simpa using (put32_read32 a b c d).symm ▸ rfl

end Lakeport.Web.Wire.Raw
