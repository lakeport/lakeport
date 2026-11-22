import LakeportDataCodec.Signatures
namespace Lakeport.DataCodec
open Lakeport.Codec
@[simp] theorem except_pure_value (value : α) : (pure value : Except ε α) = .ok value := rfl
@[simp] theorem except_ok_bind (value : α) (f : α → Except ε β) :
    (Bind.bind (.ok value : Except ε α) f) = f value := rfl
@[simp] theorem except_error_bind (error : ε) (f : α → Except ε β) :
    (Bind.bind (.error error : Except ε α) f) = .error error := rfl
@[simp] theorem except_ok_map (value : α) (f : α → β) :
    (f <$> (.ok value : Except ε α)) = .ok (f value) := rfl
@[simp] theorem except_error_map (error : ε) (f : α → β) :
    (f <$> (.error error : Except ε α)) = .error error := rfl

def natWidth (n : Nat) : Nat :=
  if n = 0 then 0 else 1 + natWidth (n / 256)
termination_by n
decreasing_by exact Nat.div_lt_self (by omega) (by decide)

theorem go_width (fuel n : Nat) (acc : ByteArray) (bound : n < 256^fuel) :
    (natLE.go n fuel acc).size = acc.size + natWidth n := by
  induction fuel generalizing n acc with
  | zero =>
    have zero : n = 0 := by simp at bound; omega
    subst n; simp [natLE.go,natWidth]
  | succ fuel ih =>
    by_cases zero : n = 0
    · subst n; simp [natLE.go,natWidth]
    · have quotient : n / 256 < 256^fuel := by
        rw [Nat.pow_succ] at bound
        exact (Nat.div_lt_iff_lt_mul (by decide : 0 < 256)).2 bound
      simp only [natLE.go]
      rw [ih _ _ quotient]
      have step : natWidth n = 1 + natWidth (n / 256) := by
        have eq := natWidth.eq_1 n
        simpa only [if_neg zero] using eq
      rw [step]
      simp [Nat.add_assoc,Nat.add_comm,Nat.add_left_comm]

theorem magnitude_size (n : Nat) : (magnitude n).length = natWidth n := by
  have h := go_width _ n ByteArray.empty (natLE_fuel n)
  simpa [magnitude,natLE] using h

/-- No exponent is constructed by the new executable width admission. -/
def boundedMagnitude (width n : Nat) : Except Error Bytes :=
  if natWidth n ≤ width then .ok (magnitude n) else .error .natTooWide

theorem bounded_magnitude_size (width n : Nat) (bytes : Bytes)
    (done : boundedMagnitude width n = .ok bytes) : bytes.length ≤ width := by
  unfold boundedMagnitude at done
  split at done
  · cases done; simpa [magnitude_size] using (by assumption : natWidth n ≤ width)
  · contradiction

@[ext] theorem cursor_ext (a b : Cursor) (bytes : a.bytes = b.bytes) : a = b := by
  cases a with
  | mk ab ar ah => cases b with
    | mk bb br bh => dsimp at bytes; subst bb; have same : ar = br := ah.symm.trans bh; cases same; rfl

def prepend (bytes : Bytes) (tail : Cursor) : Cursor :=
  ⟨bytes ++ tail.bytes,bytes.length + tail.remaining,by simp [tail.exactRemaining]⟩
@[simp] theorem prepend_nil (tail : Cursor) : prepend [] tail = tail := by apply cursor_ext; simp [prepend]
@[simp] theorem prepend_append (a b : Bytes) (tail : Cursor) :
    prepend (a ++ b) tail = prepend a (prepend b tail) := by apply cursor_ext; simp [prepend,List.append_assoc]

theorem cursor_u32_roundtrip (n : Nat) (tail : Cursor) (bound : n < 2^32) :
    readU32Cursor (prepend (u32Bytes n) tail) = .ok (n,tail) := by
  have parsed : parseU32 (prepend (u32Bytes n) tail).bytes = .ok (n,tail.bytes) :=
    u32_prefix_roundtrip n tail.bytes bound
  unfold readU32Cursor
  split
  · rename_i error found
    have impossible := found.symm.trans parsed
    contradiction
  · rename_i value suffix found
    have same : (value,suffix) = (n,tail.bytes) := Except.ok.inj (found.symm.trans parsed)
    cases same
    congr 2
    apply cursor_ext
    rfl

theorem cursor_u32_converse (input tail : Cursor) (n : Nat)
    (done : readU32Cursor input = .ok (n,tail)) :
    n < 2^32 ∧ input = prepend (u32Bytes n) tail := by
  have law := cursor_u32_consumed input n tail done
  exact ⟨law.1,cursor_ext _ _ law.2.1⟩

def takeBytes (n : Nat) (input : Cursor) : Except Error (Bytes × Cursor) :=
  if enough : n ≤ input.remaining then
    .ok (input.bytes.take n,⟨input.bytes.drop n,input.remaining - n,by
      simp [input.exactRemaining]⟩)
  else .error .truncated

theorem take_bytes_roundtrip (bytes : Bytes) (tail : Cursor) :
    takeBytes bytes.length (prepend bytes tail) = .ok (bytes,tail) := by
  unfold takeBytes prepend
  simp only [Nat.le_add_right, dite_true, List.take_left,List.drop_left]
  congr 2
  apply cursor_ext
  rfl

theorem take_bytes_converse (n : Nat) (input tail : Cursor) (bytes : Bytes)
    (done : takeBytes n input = .ok (bytes,tail)) :
    bytes.length = n ∧ input = prepend bytes tail := by
  unfold takeBytes at done
  split at done
  · rename_i enough
    cases done
    constructor
    · simp [List.length_take,input.exactRemaining,Nat.min_eq_left enough]
    · apply cursor_ext
      exact (List.take_append_drop n input.bytes).symm
  · contradiction

def blobBytes (bytes : Bytes) : Bytes := u32Bytes bytes.length ++ bytes
def natBytes (n : Nat) : Bytes := blobBytes (magnitude n)
def stringBytes (s : String) : Bytes := blobBytes (utf8Bytes s)

def readBlob (cap : Nat) (excess : Error) (input : Cursor) : Except Error (Bytes × Cursor) := do
  let (n,body) ← readU32Cursor input
  if n > body.remaining then .error .truncated
  else if n > cap then .error excess
  else takeBytes n body

def readNat (width : Nat) (input : Cursor) : Except Error (Nat × Cursor) := do
  let (bytes,tail) ← readBlob width .natTooWide input
  let n ← parseMagnitude bytes
  pure (n,tail)

def readString (cap : Nat) (input : Cursor) : Except Error (String × Cursor) := do
  let (bytes,tail) ← readBlob cap .tooLarge input
  let s ← parseUTF8 bytes
  pure (s,tail)

theorem blob_size (bytes : Bytes) : (blobBytes bytes).length = 4 + bytes.length := by simp [blobBytes,u32_size]
theorem nat_size (n : Nat) : (natBytes n).length = 4 + natWidth n := by simp [natBytes,blob_size,magnitude_size]
theorem string_size (s : String) : (stringBytes s).length = 4 + s.utf8ByteSize := by simp [stringBytes,blob_size,utf8_size]

theorem blob_roundtrip (bytes : Bytes) (tail : Cursor) (cap : Nat) (excess : Error)
    (range : bytes.length < 2^32) (bound : bytes.length ≤ cap) :
    readBlob cap excess (prepend (blobBytes bytes) tail) = .ok (bytes,tail) := by
  unfold blobBytes
  rw [prepend_append]
  simp only [readBlob,cursor_u32_roundtrip _ _ range,except_ok_bind]
  have enough : ¬ bytes.length > (prepend bytes tail).remaining := by dsimp [prepend]; omega
  simp only [if_neg enough,if_neg (show ¬ bytes.length > cap by omega)]
  exact take_bytes_roundtrip bytes tail

theorem nat_roundtrip (n : Nat) (tail : Cursor) (width : Nat)
    (range : natWidth n < 2^32) (bound : natWidth n ≤ width) :
    readNat width (prepend (natBytes n) tail) = .ok (n,tail) := by
  have range' : (magnitude n).length < 2^32 := by simpa only [magnitude_size] using range
  have bound' : (magnitude n).length ≤ width := by simpa only [magnitude_size] using bound
  simp [readNat,natBytes,blob_roundtrip (magnitude n) tail width .natTooWide range' bound',magnitude_roundtrip]

theorem string_roundtrip (s : String) (tail : Cursor) (cap : Nat)
    (range : s.utf8ByteSize < 2^32) (bound : s.utf8ByteSize ≤ cap) :
    readString cap (prepend (stringBytes s) tail) = .ok (s,tail) := by
  have range' : (utf8Bytes s).length < 2^32 := by simpa only [utf8_size] using range
  have bound' : (utf8Bytes s).length ≤ cap := by simpa only [utf8_size] using bound
  simp [readString,stringBytes,blob_roundtrip (utf8Bytes s) tail cap .tooLarge range' bound',utf8_roundtrip]

theorem except_bind_ok (x : Except ε α) (f : α → Except ε β) (z : β) :
    x.bind f = .ok z ↔ ∃ value, x = .ok value ∧ f value = .ok z := by
  cases x <;> simp [Except.bind]

theorem blob_converse (cap : Nat) (excess : Error) (input tail : Cursor) (bytes : Bytes)
    (done : readBlob cap excess input = .ok (bytes,tail)) :
    bytes.length < 2^32 ∧ bytes.length ≤ cap ∧ input = prepend (blobBytes bytes) tail := by
  unfold readBlob at done
  obtain ⟨⟨n,body⟩,header,bodyDone⟩ := (except_bind_ok _ _ _).mp done
  by_cases short : n > body.remaining
  · simp [short] at bodyDone
  · by_cases wide : n > cap
    · simp [short,wide] at bodyDone
    · simp only [short,wide,if_false] at bodyDone
      have taken := take_bytes_converse n body tail bytes bodyDone
      have head := cursor_u32_converse input body n header
      refine ⟨by omega,by omega,?_⟩
      rw [head.2,taken.2,← prepend_append]
      simp only [blobBytes,taken.1]

theorem nat_converse (width : Nat) (input tail : Cursor) (n : Nat)
    (done : readNat width input = .ok (n,tail)) :
    natWidth n < 2^32 ∧ natWidth n ≤ width ∧ input = prepend (natBytes n) tail := by
  unfold readNat at done
  obtain ⟨⟨bytes,rest⟩,blob,more⟩ := (except_bind_ok _ _ _).mp done
  obtain ⟨value,parsed,finished⟩ := (except_bind_ok _ _ _).mp more
  cases finished
  have canonical := magnitude_parse_converse bytes n parsed
  have law := blob_converse width .natTooWide input tail bytes blob
  rw [← canonical,magnitude_size] at law
  exact law

theorem string_converse (cap : Nat) (input tail : Cursor) (s : String)
    (done : readString cap input = .ok (s,tail)) :
    s.utf8ByteSize < 2^32 ∧ s.utf8ByteSize ≤ cap ∧ input = prepend (stringBytes s) tail := by
  unfold readString at done
  obtain ⟨⟨bytes,rest⟩,blob,more⟩ := (except_bind_ok _ _ _).mp done
  obtain ⟨value,parsed,finished⟩ := (except_bind_ok _ _ _).mp more
  cases finished
  have canonical := utf8_converse bytes s parsed
  have law := blob_converse cap .tooLarge input tail bytes blob
  rw [← canonical,utf8_size] at law
  exact law
theorem blob_consumed (cap : Nat) (excess : Error) (input tail : Cursor) (bytes : Bytes)
    (done : readBlob cap excess input = .ok (bytes,tail)) :
    input.remaining = 4 + bytes.length + tail.remaining := by
  have image := (blob_converse cap excess input tail bytes done).2.2
  have count := congrArg Cursor.remaining image
  simpa only [prepend,blob_size] using count

theorem nat_consumed (width : Nat) (input tail : Cursor) (n : Nat)
    (done : readNat width input = .ok (n,tail)) :
    input.remaining = 4 + natWidth n + tail.remaining := by
  have image := (nat_converse width input tail n done).2.2
  have count := congrArg Cursor.remaining image
  simpa only [prepend,nat_size] using count

theorem string_consumed (cap : Nat) (input tail : Cursor) (s : String)
    (done : readString cap input = .ok (s,tail)) :
    input.remaining = 4 + s.utf8ByteSize + tail.remaining := by
  have image := (string_converse cap input tail s done).2.2
  have count := congrArg Cursor.remaining image
  simpa only [prepend,string_size] using count
end Lakeport.DataCodec
