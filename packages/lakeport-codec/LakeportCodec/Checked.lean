import LakeportCodec.Basic
namespace Lakeport.Codec

inductive Error where
  | outOfBounds
  | outOfRange
  deriving DecidableEq, Repr

/-- Append an exact u32, rejecting unrepresentable Nats without truncation. -/
def appendU32 (base : ByteArray) (n : Nat) : Except Error ByteArray :=
  if n < 2 ^ 32 then .ok (Internal.pushU32 base n) else .error .outOfRange

/-- Read exactly four bytes, rejecting every incomplete window, including offsets
past the end. Nat offsets and addition do not wrap. -/
def readU32Checked (bytes : ByteArray) (offset : Nat) : Except Error Nat :=
  if offset + 4 ≤ bytes.size then .ok (readU32 bytes offset) else .error .outOfBounds

theorem appendU32_ok_iff (base out : ByteArray) (n : Nat) :
    appendU32 base n = .ok out ↔ n < 2 ^ 32 ∧ out = Internal.pushU32 base n := by
  unfold appendU32
  split <;> simp_all [eq_comm] <;> omega

theorem appendU32_error_iff (base : ByteArray) (n : Nat) :
    appendU32 base n = .error .outOfRange ↔ 2 ^ 32 ≤ n := by
  unfold appendU32
  split <;> simp_all <;> omega

theorem appendU32_size (base out : ByteArray) (n : Nat)
    (h : appendU32 base n = .ok out) : out.size = base.size + 4 := by
  obtain ⟨_, rfl⟩ := (appendU32_ok_iff _ _ _).1 h
  exact internal_pushU32_size _ _

theorem appendU32_prefix (base out : ByteArray) (n i : Nat)
    (h : appendU32 base n = .ok out) (hi : i < base.size) : out[i]! = base[i]! := by
  obtain ⟨_, rfl⟩ := (appendU32_ok_iff _ _ _).1 h
  exact internal_pushU32_prefix _ _ _ hi

theorem readU32Checked_ok_iff (bytes : ByteArray) (offset value : Nat) :
    readU32Checked bytes offset = .ok value ↔
      offset + 4 ≤ bytes.size ∧ value = readU32 bytes offset := by
  unfold readU32Checked
  split <;> simp_all [eq_comm] <;> omega

theorem readU32Checked_error_iff (bytes : ByteArray) (offset : Nat) :
    readU32Checked bytes offset = .error .outOfBounds ↔ bytes.size < offset + 4 := by
  unfold readU32Checked
  split <;> simp_all <;> omega

theorem readU32Checked_value_lt (bytes : ByteArray) (offset value : Nat)
    (h : readU32Checked bytes offset = .ok value) : value < 2 ^ 32 := by
  obtain ⟨_, rfl⟩ := (readU32Checked_ok_iff _ _ _).1 h
  have hb := decodeBytes_bound ((bytes.data.toList.drop offset).take 4)
  have hl : ((bytes.data.toList.drop offset).take 4).length ≤ 4 := by simp <;> omega
  have hp : 256 ^ ((bytes.data.toList.drop offset).take 4).length ≤ 256 ^ 4 :=
    Nat.pow_le_pow_right (by decide) hl
  unfold readU32
  omega

/-- Successful writes always read back successfully at the arbitrary base length. -/
theorem checked_roundtrip (base out : ByteArray) (n : Nat)
    (h : appendU32 base n = .ok out) : readU32Checked out base.size = .ok n := by
  obtain ⟨hn, rfl⟩ := (appendU32_ok_iff _ _ _).1 h
  simp [readU32Checked, internal_pushU32_roundtrip _ _ hn]

/-- An explicitly representable input always has a successful write and read. -/
theorem checked_roundtrip_of_lt (base : ByteArray) (n : Nat) (hn : n < 2 ^ 32) :
    (appendU32 base n).bind (fun out => readU32Checked out base.size) = .ok n := by
  simp [appendU32, hn, Except.bind, readU32Checked, internal_pushU32_roundtrip _ _ hn]

end Lakeport.Codec
