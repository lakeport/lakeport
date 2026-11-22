import LakeportCodec.Basic
import Init.Data.String.Basic
namespace Lakeport.DataCodec
open Lakeport.Codec
abbrev Bytes := List UInt8
inductive Error where
  | truncated | badMagic | badVersion | badTag | nonCanonicalNat | malformedUTF8
  | trailingBytes | tooLarge | tooDeep | natTooWide
  deriving Repr, DecidableEq, BEq

def toArray (bs : Bytes) : ByteArray := ⟨bs.toArray⟩
def toList (bs : ByteArray) : Bytes := bs.data.toList
@[simp] theorem list_array (bs : Bytes) : toList (toArray bs) = bs := by simp [toList,toArray]
@[simp] theorem array_list (bs : ByteArray) : toArray (toList bs) = bs := by cases bs; simp [toList,toArray]
@[simp] theorem array_size (bs : Bytes) : (toArray bs).size = bs.length := by simp [toArray,ByteArray.size]
@[simp] theorem list_size (bs : ByteArray) : (toList bs).length = bs.size := by rfl

def u32Bytes (n : Nat) : Bytes := toList (Internal.pushU32 ByteArray.empty n)
def encodeU32 (n : Nat) : Except Error Bytes :=
  if n < 2^32 then .ok (u32Bytes n) else .error .tooLarge
def parseU32 : Bytes → Except Error (Nat × Bytes)
  | a::b::c::d::rest => .ok (readU32 (toArray [a,b,c,d]) 0,rest)
  | _ => .error .truncated

theorem read_four (a b c d : UInt8) :
    readU32 (toArray [a,b,c,d]) 0 = decodeBytes [a,b,c,d] := by simp [readU32,toArray]
theorem u32_size (n : Nat) : (u32Bytes n).length = 4 := by simp [u32Bytes]
theorem u32_decode (n : Nat) (h : n < 2^32) : decodeBytes (u32Bytes n) = n := by
  have hr := internal_pushU32_roundtrip ByteArray.empty n h
  simpa [readU32,u32Bytes,toList,Internal.pushU32] using hr

theorem decode_injective_length (a b : Bytes) (len : a.length = b.length)
    (same : decodeBytes a = decodeBytes b) : a = b := by
  induction a generalizing b with
  | nil => cases b <;> simp_all
  | cons x xs ih =>
    cases b with
    | nil => simp at len
    | cons y ys =>
      have hx := x.toNat_lt
      have hy := y.toNat_lt
      simp only [decodeBytes] at same
      have heads : x.toNat = y.toNat := by omega
      have tails : decodeBytes xs = decodeBytes ys := by omega
      have eq : x = y := UInt8.toNat_inj.mp heads
      subst y
      exact congrArg (List.cons x) (ih ys (by simpa using len) tails)

theorem u32_converse (a b c d : UInt8) :
    u32Bytes (readU32 (toArray [a,b,c,d]) 0) = [a,b,c,d] := by
  have bound : decodeBytes [a,b,c,d] < 2^32 := by
    have hb := decodeBytes_bound [a,b,c,d]
    simp only [List.length_cons,List.length_nil] at hb
    omega
  rw [read_four]
  apply decode_injective_length
  · simp [u32_size]
  · exact u32_decode _ bound

theorem u32_prefix_roundtrip (n : Nat) (rest : Bytes) (h : n < 2^32) :
    parseU32 (u32Bytes n ++ rest) = .ok (n,rest) := by
  have size := u32_size n
  generalize hb : u32Bytes n = bs at *
  cases bs with
  | nil => simp at size
  | cons a bs => cases bs with
    | nil => simp at size
    | cons b bs => cases bs with
      | nil => simp at size
      | cons c bs => cases bs with
        | nil => simp at size
        | cons d bs =>
          have empty : bs = [] := by simpa using size
          subst bs
          have value := u32_decode n h
          rw [hb] at value
          simp [parseU32,read_four,value]

theorem u32_prefix_converse (bytes rest : Bytes) (n : Nat)
    (done : parseU32 bytes = .ok (n,rest)) :
    n < 2^32 ∧ bytes = u32Bytes n ++ rest ∧ bytes.length = rest.length + 4 := by
  cases bytes with
  | nil => contradiction
  | cons a bs => cases bs with
    | nil => contradiction
    | cons b bs => cases bs with
      | nil => contradiction
      | cons c bs => cases bs with
        | nil => contradiction
        | cons d tail =>
          cases done
          have bound := decodeBytes_bound [a,b,c,d]
          refine ⟨?_,?_,by simp⟩
          · simpa [read_four] using bound
          · rw [u32_converse]; rfl

/-- Canonical high digit: empty zero, otherwise the final byte is nonzero. -/
def CanonicalMagnitude (bs : Bytes) : Prop := bs.getLast? ≠ some 0
instance (bs : Bytes) : Decidable (CanonicalMagnitude bs) := inferInstanceAs (Decidable (bs.getLast? ≠ some 0))
def magnitude (n : Nat) : Bytes := toList (natLE n)

theorem canonical_tail (a b : UInt8) (bs : Bytes) :
    CanonicalMagnitude (a::b::bs) ↔ CanonicalMagnitude (b::bs) := by simp [CanonicalMagnitude]
theorem canonical_positive (a : UInt8) (bs : Bytes) (h : CanonicalMagnitude (a::bs)) :
    0 < decodeBytes (a::bs) := by
  induction bs generalizing a with
  | nil =>
    have nonzero : a ≠ 0 := by simpa [CanonicalMagnitude] using h
    have positive : 0 < a.toNat := by
      have hn : a.toNat ≠ 0 := by intro eq; apply nonzero; exact UInt8.toNat_inj.mp eq
      omega
    simpa [decodeBytes] using positive
  | cons b bs ih =>
    have hi := ih b ((canonical_tail a b bs).mp h)
    simp only [decodeBytes] at *
    omega

theorem go_list (bs : Bytes) (fuel : Nat) (acc : ByteArray)
    (canonical : CanonicalMagnitude bs) (enough : bs.length ≤ fuel) :
    toList (natLE.go (decodeBytes bs) fuel acc) = toList acc ++ bs := by
  induction bs generalizing fuel acc with
  | nil => simp [decodeBytes,natLE.go]
  | cons a bs ih =>
    have positive := canonical_positive a bs canonical
    have digit : (decodeBytes (a::bs) % 256).toUInt8 = a := by
      apply UInt8.toNat_inj.mp
      have ha := a.toNat_lt
      simp only [decodeBytes,UInt8.toNat_ofNat',Nat.toUInt8]
      omega
    have quotient : decodeBytes (a::bs) / 256 = decodeBytes bs := by
      have ha := a.toNat_lt
      simp only [decodeBytes]
      omega
    cases fuel with
    | zero => simp at enough
    | succ fuel =>
      have tail : CanonicalMagnitude bs := by
        cases bs with
        | nil => simp [CanonicalMagnitude]
        | cons b bs => exact (canonical_tail a b bs).mp canonical
      have hn : decodeBytes (a::bs) ≠ 0 := by omega
      simp only [natLE.go]
      rw [digit,quotient]
      rw [ih fuel (acc.push a) tail (by simp_all)]
      simp [toList,ByteArray.data_push,Array.toList_push,List.append_assoc]

theorem go_fuel_unique (fuel other n : Nat) (acc : ByteArray)
    (h : n < 256^fuel) (hother : n < 256^other) :
    natLE.go n fuel acc = natLE.go n other acc := by
  induction fuel generalizing other n acc with
  | zero =>
    have hn : n = 0 := by simp at h; omega
    subst n; simp [natLE.go]
  | succ fuel ih =>
    by_cases hn : n = 0
    · subst n; simp [natLE.go]
    · cases other with
      | zero => simp at hother; omega
      | succ other =>
        have hf : n / 256 < 256^fuel := by
          rw [Nat.pow_succ] at h
          exact (Nat.div_lt_iff_lt_mul (by decide : 0 < 256)).2 h
        have ho : n / 256 < 256^other := by
          rw [Nat.pow_succ] at hother
          exact (Nat.div_lt_iff_lt_mul (by decide : 0 < 256)).2 hother
        simp only [natLE.go]
        exact ih other (n / 256) _ hf ho

theorem magnitude_converse (bs : Bytes) (canonical : CanonicalMagnitude bs) :
    magnitude (decodeBytes bs) = bs := by
  unfold magnitude natLE
  rw [go_fuel_unique _ bs.length _ _ (natLE_fuel _) (decodeBytes_bound bs)]
  simpa [toList] using go_list bs bs.length ByteArray.empty canonical (by omega)
theorem magnitude_decode (n : Nat) : decodeBytes (magnitude n) = n := natLE_roundtrip n
theorem magnitude_canonical (n : Nat) : CanonicalMagnitude (magnitude n) := by
  intro bad
  obtain ⟨initial,split⟩ := List.getLast?_eq_some_iff.mp bad
  have decoded : decodeNat (toArray initial) = n := by
    have correct := magnitude_decode n
    rw [split,decodeBytes_append] at correct
    simpa [decodeNat,decodeBytes,toArray] using correct
  have shortest := natLE_shortest n (toArray initial) decoded
  have len : (natLE n).size = initial.length + 1 := by
    have := congrArg List.length split
    simpa [magnitude] using this
  simp only [array_size] at shortest
  omega

theorem magnitude_width (n width : Nat) (bound : n < 256^width) :
    (magnitude n).length ≤ width := by
  have size := go_size_le width (n.log2 / 8 + 1) n ByteArray.empty bound
  simpa [magnitude,natLE] using size

def utf8Bytes (s : String) : Bytes := toList s.toUTF8
def parseUTF8 (bs : Bytes) : Except Error String :=
  match String.fromUTF8? (toArray bs) with
  | none => .error .malformedUTF8
  | some s => .ok s

theorem utf8_roundtrip (s : String) : parseUTF8 (utf8Bytes s) = .ok s := by
  unfold parseUTF8 utf8Bytes
  rw [array_list]
  unfold String.fromUTF8?
  simp only [String.toUTF8_eq_toByteArray]
  rw [dite_eq_left s.isValidUTF8]
  have same : String.fromUTF8 s.toByteArray s.isValidUTF8 = s := by
    apply String.toByteArray_inj.mp
    rfl
  rw [same]
theorem utf8_converse (bs : Bytes) (s : String) (done : parseUTF8 bs = .ok s) :
    utf8Bytes s = bs := by
  by_cases valid : (toArray bs).IsValidUTF8
  · simp only [parseUTF8,String.fromUTF8?,valid,dite_true] at done
    cases done
    exact list_array bs
  · simp [parseUTF8,String.fromUTF8?,valid] at done

theorem utf8_strict (bs : Bytes) : parseUTF8 bs = .error .malformedUTF8 ↔ ¬ (toArray bs).IsValidUTF8 := by
  by_cases valid : (toArray bs).IsValidUTF8 <;> simp [parseUTF8,String.fromUTF8?,valid]

theorem utf8_size (s : String) : (utf8Bytes s).length = s.utf8ByteSize := by
  simp [utf8Bytes]
theorem encode_u32_ok (n : Nat) (bound : n < 2^32) : encodeU32 n = .ok (u32Bytes n) := by simp [encodeU32,bound]
theorem encode_u32_range (n : Nat) : encodeU32 n = .error .tooLarge ↔ 2^32 ≤ n := by
  unfold encodeU32; split <;> simp_all <;> omega
theorem u32_truncated (bytes : Bytes) (short : bytes.length < 4) : parseU32 bytes = .error .truncated := by
  cases bytes with
  | nil => rfl
  | cons a bs => cases bs with
    | nil => rfl
    | cons b bs => cases bs with
      | nil => rfl
      | cons c bs => cases bs with
        | nil => rfl
        | cons d tail => simp at short; omega

def parseMagnitude (bs : Bytes) : Except Error Nat :=
  if CanonicalMagnitude bs then .ok (decodeBytes bs) else .error .nonCanonicalNat
/-- The numeral bound is checked before constructing natLE output. -/
def encodeMagnitude (maxNatBytes n : Nat) : Except Error Bytes :=
  if n < 256^maxNatBytes then .ok (magnitude n) else .error .natTooWide

theorem magnitude_roundtrip (n : Nat) : parseMagnitude (magnitude n) = .ok n := by
  simp [parseMagnitude,magnitude_canonical,magnitude_decode]
theorem magnitude_parse_converse (bs : Bytes) (n : Nat) (done : parseMagnitude bs = .ok n) :
    magnitude n = bs := by
  unfold parseMagnitude at done
  split at done
  · cases done; exact magnitude_converse bs (by assumption)
  · contradiction
theorem magnitude_encode_width (width n : Nat) (bs : Bytes) (done : encodeMagnitude width n = .ok bs) :
    bs.length ≤ width ∧ parseMagnitude bs = .ok n := by
  unfold encodeMagnitude at done
  split at done
  · rename_i bound
    cases done
    exact ⟨magnitude_width n width bound,magnitude_roundtrip n⟩
  · contradiction

/-- A parser cursor carries an exact remaining count; only construction computes
    length. No recursive suffix-length computation is needed by readU32Cursor. -/
structure Cursor where
  bytes : Bytes
  remaining : Nat
  exactRemaining : bytes.length = remaining

def cursor (bs : Bytes) : Cursor := ⟨bs,bs.length,rfl⟩
def readU32Cursor (input : Cursor) : Except Error (Nat × Cursor) :=
  match done : parseU32 input.bytes with
  | .error e => .error e
  | .ok (n,rest) => .ok (n,⟨rest,input.remaining - 4,by
      have consumed := (u32_prefix_converse input.bytes rest n done).2.2
      have exactCount := input.exactRemaining
      omega⟩)

theorem cursor_u32_consumed (input : Cursor) (n : Nat) (rest : Cursor)
    (done : readU32Cursor input = .ok (n,rest)) :
    n < 2^32 ∧ input.bytes = u32Bytes n ++ rest.bytes ∧ input.remaining = rest.remaining + 4 := by
  unfold readU32Cursor at done
  split at done
  · contradiction
  · rename_i value suffix parsed
    cases done
    have exactCount := input.exactRemaining
    have law := u32_prefix_converse input.bytes suffix n parsed
    have consumed := law.2.2
    exact ⟨law.1,law.2.1,by dsimp; omega⟩
theorem checked_u32_prefix_roundtrip (n : Nat) (encoded rest : Bytes)
    (done : encodeU32 n = .ok encoded) : parseU32 (encoded ++ rest) = .ok (n,rest) := by
  unfold encodeU32 at done
  split at done
  · cases done; exact u32_prefix_roundtrip n rest (by assumption)
  · contradiction
theorem checked_u32_prefix_converse (input rest : Bytes) (n : Nat)
    (done : parseU32 input = .ok (n,rest)) :
    encodeU32 n = .ok (u32Bytes n) ∧ input = u32Bytes n ++ rest :=
  ⟨encode_u32_ok n (u32_prefix_converse input rest n done).1,(u32_prefix_converse input rest n done).2.1⟩
theorem arbitrary_nat_representable (n : Nat) : ∃ width, encodeMagnitude width n = .ok (magnitude n) := by
  refine ⟨n.log2 / 8 + 1,?_⟩
  simp [encodeMagnitude,natLE_fuel]
end Lakeport.DataCodec
