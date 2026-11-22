import Init.Data.ByteArray.Lemmas
import Init.Data.Nat.Lemmas
import Init.Data.UInt.Lemmas
import Init.Data.UInt.Bitwise
import Init.Omega

namespace Lakeport.Codec

def natLE (n : Nat) : ByteArray :=
  go n (n.log2 / 8 + 1) ByteArray.empty
where
  go : Nat → Nat → ByteArray → ByteArray
    | 0, _, acc => acc
    | _, 0, acc => acc
    | m, fuel + 1, acc => go (m / 256) fuel (acc.push (m % 256).toUInt8)

namespace Internal
/-- Unchecked fixed-width primitive; framework callers use appendU32. -/
def pushU32 (b : ByteArray) (n : Nat) : ByteArray :=
  let v := n.toUInt32
  b.push (v &&& 0xFF).toUInt8 |>.push ((v >>> 8) &&& 0xFF).toUInt8
   |>.push ((v >>> 16) &&& 0xFF).toUInt8 |>.push ((v >>> 24) &&& 0xFF).toUInt8

end Internal

@[simp] theorem internal_pushU32_size (b : ByteArray) (n : Nat) :
    (Internal.pushU32 b n).size = b.size + 4 := by simp [Internal.pushU32]
theorem internal_pushU32_prefix (b : ByteArray) (n i : Nat) (h : i < b.size) :
    (Internal.pushU32 b n)[i]! = b[i]! := by
  unfold Internal.pushU32
  rw [ByteArray.getElem!_push_lt _ _ _ (by simp <;> omega)]
  rw [ByteArray.getElem!_push_lt _ _ _ (by simp <;> omega)]
  rw [ByteArray.getElem!_push_lt _ _ _ (by simp <;> omega)]
  exact ByteArray.getElem!_push_lt _ _ _ h
/-- Mathematical little-endian evaluation, independent of the application encoder. -/
def decodeBytes : List UInt8 → Nat
  | [] => 0
  | b :: bs => b.toNat + 256 * decodeBytes bs

def decodeNat (b : ByteArray) : Nat := decodeBytes b.data.toList

theorem decodeBytes_append (a b : List UInt8) :
    decodeBytes (a ++ b) = decodeBytes a + 256 ^ a.length * decodeBytes b := by
  induction a with
  | nil => simp [decodeBytes]
  | cons x xs ih =>
    simp only [List.cons_append, decodeBytes, ih, List.length_cons, Nat.pow_succ]
    simp [Nat.mul_add, Nat.mul_assoc, Nat.mul_comm, Nat.add_assoc]

theorem decodeNat_push (a : ByteArray) (b : UInt8) :
    decodeNat (a.push b) = decodeNat a + 256 ^ a.size * b.toNat := by
  simp [decodeNat, ByteArray.data_push, Array.toList_push, decodeBytes_append, decodeBytes]

theorem go_roundtrip (fuel n : Nat) (acc : ByteArray) (h : n < 256 ^ fuel) :
    decodeNat (natLE.go n fuel acc) = decodeNat acc + 256 ^ acc.size * n := by
  induction fuel generalizing n acc with
  | zero =>
    have : n = 0 := by simp at h; omega
    subst n; simp [natLE.go]
  | succ f ih =>
    by_cases hn : n = 0
    · subst n; simp [natLE.go]
    · have hq : n / 256 < 256 ^ f := by
        rw [Nat.pow_succ] at h
        exact (Nat.div_lt_iff_lt_mul (by decide)).2 h
      simp only [natLE.go]
      rw [ih _ _ hq, decodeNat_push, ByteArray.size_push]
      have digit : (n % 256).toUInt8.toNat = n % 256 := by simp
      rw [digit, Nat.pow_succ]
      have eqn := Nat.mod_add_div n 256
      calc
        _ = decodeNat acc + 256 ^ acc.size * (n % 256 + 256 * (n / 256)) := by
          simp [Nat.add_mul, Nat.mul_assoc, Nat.add_assoc, Nat.mul_comm, Nat.mul_left_comm]
        _ = _ := by rw [eqn]

theorem natLE_fuel (n : Nat) : n < 256 ^ (n.log2 / 8 + 1) := by
  have h := Nat.lt_log2_self (n := n)
  have he : n.log2 + 1 ≤ 8 * (n.log2 / 8 + 1) := by omega
  have hp : 2 ^ (n.log2 + 1) ≤ 2 ^ (8 * (n.log2 / 8 + 1)) := Nat.pow_le_pow_right (by decide) he
  have eqp : 2 ^ (8 * (n.log2 / 8 + 1)) = 256 ^ (n.log2 / 8 + 1) := by
    rw [Nat.pow_mul]
  omega

theorem natLE_roundtrip (n : Nat) : decodeNat (natLE n) = n := by
  unfold natLE
  rw [go_roundtrip _ _ _ (natLE_fuel n)]
  simp [decodeNat, decodeBytes]

/-- Canonical unsigned magnitude: zero is empty, otherwise the high byte is nonzero. -/
def Canonical (b : ByteArray) : Prop :=
  b.size = 0 ∨ b[b.size - 1]! ≠ 0

theorem go_high_nonzero (fuel n : Nat) (acc : ByteArray)
    (hn : 0 < n) (h : n < 256 ^ fuel) :
    acc.size < (natLE.go n fuel acc).size ∧
    (natLE.go n fuel acc)[(natLE.go n fuel acc).size - 1]! ≠ 0 := by
  induction fuel generalizing n acc with
  | zero => simp at h; omega
  | succ f ih =>
    have hn' : n ≠ 0 := by omega
    have hq : n / 256 < 256 ^ f := by
      rw [Nat.pow_succ] at h
      exact (Nat.div_lt_iff_lt_mul (by decide)).2 h
    by_cases hzero : n / 256 = 0
    · have hnlt : n < 256 := by omega
      have digit : (n % 256).toUInt8 ≠ 0 := by
        intro hz
        have := congrArg UInt8.toNat hz
        simp [Nat.mod_eq_of_lt hnlt] at this
        omega
      simp only [natLE.go, hzero]
      constructor
      · simp
      · simpa only [ByteArray.size_push, Nat.add_sub_cancel, ByteArray.getElem!_push_eq] using digit
    · have hi := ih (n / 256) (acc.push (n % 256).toUInt8) (by omega) hq
      simp only [natLE.go]
      exact ⟨by have := hi.1; simp only [ByteArray.size_push] at this; omega, hi.2⟩

theorem natLE_canonical (n : Nat) : Canonical (natLE n) := by
  by_cases hn : n = 0
  · subst n; exact Or.inl (by rfl)
  · exact Or.inr (go_high_nonzero _ _ _ (by omega) (natLE_fuel n)).2

/-- Decode a four-byte LE field at a byte offset, independently of Internal.pushU32. -/
def readU32 (b : ByteArray) (offset : Nat) : Nat :=
  decodeBytes ((b.data.toList.drop offset).take 4)

theorem readU32_push (b : ByteArray) (n : Nat) :
    readU32 (Internal.pushU32 b n) b.size =
      ((n.toUInt32 &&& 255).toUInt8).toNat +
      256 * (((n.toUInt32 >>> 8) &&& 255).toUInt8).toNat +
      65536 * (((n.toUInt32 >>> 16) &&& 255).toUInt8).toNat +
      16777216 * (((n.toUInt32 >>> 24) &&& 255).toUInt8).toNat := by
  simp [readU32, Internal.pushU32, ByteArray.data_push, Array.toList_push,
    decodeBytes, Nat.mul_add, Nat.add_assoc, ← Nat.mul_assoc]

theorem masked_byte (v : UInt32) (k : UInt32) :
    (((v >>> k) &&& 255).toUInt8).toNat =
      (v.toNat / 2 ^ (k.toNat % 32)) % 256 := by
  simp only [UInt32.toNat_toUInt8, UInt32.toNat_and, UInt32.toNat_shiftRight]
  change ((v.toNat >>> (k.toNat % 32)) &&& (2 ^ 8 - 1)) % 256 = _
  rw [Nat.and_two_pow_sub_one_eq_mod, Nat.shiftRight_eq_div_pow]
  simp

theorem internal_pushU32_roundtrip (b : ByteArray) (n : Nat) (hn : n < 2 ^ 32) :
    readU32 (Internal.pushU32 b n) b.size = n := by
  rw [readU32_push]
  have low : ((n.toUInt32 &&& 255).toUInt8).toNat = n % 256 := by
    have hh := masked_byte n.toUInt32 0
    simpa [Nat.mod_eq_of_lt hn] using hh
  rw [low, masked_byte, masked_byte, masked_byte]
  simp only [Nat.toUInt32, UInt32.toNat_ofNat', Nat.mod_eq_of_lt hn]
  change n % 256 + 256 * (n / 256 % 256) + 65536 * (n / 65536 % 256) +
    16777216 * (n / 16777216 % 256) = n
  omega

theorem decodeBytes_bound (bs : List UInt8) : decodeBytes bs < 256 ^ bs.length := by
  induction bs with
  | nil => simp [decodeBytes]
  | cons b bs ih =>
    have hb := b.toNat_lt
    simp only [decodeBytes, List.length_cons, Nat.pow_succ]
    omega

theorem go_size_le (k fuel n : Nat) (acc : ByteArray) (h : n < 256 ^ k) :
    (natLE.go n fuel acc).size ≤ acc.size + k := by
  induction k generalizing fuel n acc with
  | zero =>
    have : n = 0 := by simp at h; omega
    subst n; simp [natLE.go]
  | succ k ih =>
    cases fuel with
    | zero => cases n <;> simp [natLE.go]
    | succ fuel =>
      by_cases hn : n = 0
      · subst n; simp [natLE.go]
      · have hq : n / 256 < 256 ^ k := by
          rw [Nat.pow_succ] at h
          exact (Nat.div_lt_iff_lt_mul (by decide)).2 h
        have hi := ih fuel (n / 256) (acc.push (n % 256).toUInt8) hq
        simp only [natLE.go]
        simp only [ByteArray.size_push] at hi
        omega

/-- No byte sequence evaluating to n can be shorter than the actual natLE n. -/
theorem natLE_shortest (n : Nat) (bs : ByteArray) (h : decodeNat bs = n) :
    (natLE n).size ≤ bs.size := by
  have hb : n < 256 ^ bs.size := by
    have := decodeBytes_bound bs.data.toList
    have hb' : decodeNat bs < 256 ^ bs.size := by simpa [decodeNat] using this
    simpa [h] using hb'
  have hg := go_size_le bs.size (n.log2 / 8 + 1) n ByteArray.empty hb
  simpa [natLE] using hg

theorem natLE_empty_iff (n : Nat) : (natLE n).size = 0 ↔ n = 0 := by
  constructor
  · intro h
    have hr := natLE_roundtrip n
    have he : natLE n = ByteArray.empty := by simpa using h
    rw [he] at hr
    simpa [decodeNat, decodeBytes] using hr.symm
  · intro h; subst n; rfl

theorem natLE_injective (a b : Nat) (h : natLE a = natLE b) : a = b := by
  have := congrArg decodeNat h
  simpa [natLE_roundtrip] using this

end Lakeport.Codec
