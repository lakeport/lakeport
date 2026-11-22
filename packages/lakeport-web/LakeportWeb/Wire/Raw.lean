import LakeportDataCodec.Term
import LakeportCodec.Checked
import LakeportWeb.Wire.UInt32
import Init.Data.String.Basic

namespace Lakeport.Web.Wire.Raw

def magic : UInt32 := 0x5452504C
def frameVersion : UInt32 := 2
def maxBytes : Nat := 2 ^ 31 - 1

/-- Stock String is an exact UTF-8 ByteArray plus a validity proof. -/
def utf8 (s : String) : Bytes := s.toUTF8.data.toList

def parseUTF8 (bs : Bytes) : Option String :=
  String.fromUTF8? bs.toByteArray

theorem bytes_toByteArray_toList (b : ByteArray) :
    b.data.toList.toByteArray = b := by
  apply ByteArray.ext
  apply Array.toList_inj.mp
  simpa using (List.toList_data_toByteArray (l := b.data.toList))

theorem parseUTF8_utf8 (s : String) : parseUTF8 (utf8 s) = some s := by
  unfold parseUTF8 utf8
  rw [bytes_toByteArray_toList]
  unfold String.fromUTF8?
  have hvalid : s.toUTF8.IsValidUTF8 := by simpa using s.isValidUTF8
  split
  · congr 1
  · rename_i h
    exact False.elim (h hvalid)

theorem utf8_parseUTF8 (bs : Bytes) (s : String)
    (h : parseUTF8 bs = some s) : utf8 s = bs := by
  unfold parseUTF8 String.fromUTF8? at h
  split at h
  · cases h
    simp [utf8, String.fromUTF8]
  · simp at h

theorem utf8_length (s : String) : (utf8 s).length = s.utf8ByteSize := by
  simp [utf8, String.toUTF8_eq_toByteArray, String.size_toByteArray]

theorem nat_toUInt32_round (n : Nat) (h : n < 2 ^ 32) :
    n.toUInt32.toNat = n := by
  simp [Nat.toUInt32, UInt32.toNat_ofNat']
  omega

structure Record where
  tag : UInt32
  numbers : List UInt32
  texts : List String
  payload : Option Lakeport.Signals.Term := none
  deriving Repr, DecidableEq, BEq

structure Frame where
  schemaVersion : UInt32
  records : List Record
  deriving Repr, DecidableEq, BEq

inductive Error where
  | tooLarge | truncated | badMagic | badVersion | malformedUTF8
  | trailingBytes | impossibleCount | malformedPayload
  deriving Repr, DecidableEq, BEq

private def u32Max : Nat := 2 ^ 32 - 1

/-- Physical admission is separate from typed AST construction. -/
def payloadAdmitted : Option Lakeport.Signals.Term → Prop
  | none => True
  | some t => Lakeport.DataCodec.termDepth t ≤ 512 ∧
      Lakeport.DataCodec.termSize t ≤ maxBytes ∧
      Lakeport.DataCodec.termWidth t ≤ maxBytes

instance (p : Option Lakeport.Signals.Term) : Decidable (payloadAdmitted p) := by
  cases p <;> unfold payloadAdmitted <;> infer_instance

def encodePayload : Option Lakeport.Signals.Term → Bytes
  | none => put32 0
  | some t => put32 1 ++ put32 (Lakeport.DataCodec.termSize t).toUInt32 ++
      Lakeport.DataCodec.termBytes t

def payloadSize : Option Lakeport.Signals.Term → Nat
  | none => 0
  | some t => 4 + Lakeport.DataCodec.termSize t

theorem encodePayload_length (p : Option Lakeport.Signals.Term) :
    (encodePayload p).length = 4 + payloadSize p := by
  cases p <;> simp [encodePayload, payloadSize, put32, Lakeport.DataCodec.term_size]
  <;> omega

def payloadLimits : Lakeport.DataCodec.Limits :=
  ⟨maxBytes, 512, maxBytes, by decide⟩

def readPayload (bs : Bytes) : Except Error (Option Lakeport.Signals.Term × Bytes) := do
  let some (flag, rest) := read32 bs | .error .truncated
  if flag = 0 then return (none, rest)
  else if flag = 1 then
    let some (len, body) := read32 rest | .error .truncated
    if len.toNat > body.length then .error .truncated else
    match Lakeport.DataCodec.parseTerm payloadLimits
        (Lakeport.DataCodec.cursor (body.take len.toNat)) with
    | .error _ => .error .malformedPayload
    | .ok (term, tail) =>
      if tail.bytes.isEmpty then return (some term, body.drop len.toNat)
      else .error .malformedPayload
  else .error .malformedPayload

theorem readPayload_encode (p : Option Lakeport.Signals.Term) (tail : Bytes)
    (h : payloadAdmitted p) :
    readPayload (encodePayload p ++ tail) = .ok (p, tail) := by
  cases p with
  | none => simp [readPayload, encodePayload, read32_put32]
  | some t =>
    obtain ⟨hd, hs, hw⟩ := h
    have hn : (Lakeport.DataCodec.termSize t).toUInt32.toNat =
        Lakeport.DataCodec.termSize t := nat_toUInt32_round _ (by unfold maxBytes at hs; omega)
    have he : Lakeport.DataCodec.encodeTerm payloadLimits t =
        .ok (Lakeport.DataCodec.termBytes t) :=
      (Lakeport.DataCodec.encode_term_image _ _ _).mpr ⟨hd, hw, hs, rfl⟩
    have hp := Lakeport.DataCodec.encoded_term_prefix payloadLimits t _
      (Lakeport.DataCodec.cursor []) he (by simpa [payloadLimits, Lakeport.DataCodec.cursor, Lakeport.DataCodec.term_size] using hs)
    have hc : Lakeport.DataCodec.prepend (Lakeport.DataCodec.termBytes t)
        (Lakeport.DataCodec.cursor []) = Lakeport.DataCodec.cursor (Lakeport.DataCodec.termBytes t) := by
      apply Lakeport.DataCodec.cursor_ext
      simp [Lakeport.DataCodec.prepend, Lakeport.DataCodec.cursor]
    rw [hc] at hp
    simp [readPayload, encodePayload, List.append_assoc, read32_put32, hn,
      hp, Nat.not_lt.mpr (Nat.le_add_right _ _)]
    simp only [Lakeport.DataCodec.cursor, Lakeport.DataCodec.term_size] at hp
    simp [Lakeport.DataCodec.term_size, hp, Nat.not_lt.mpr (Nat.le_add_right _ _), Lakeport.DataCodec.cursor]

theorem readPayload_laws (bs : Bytes) (p : Option Lakeport.Signals.Term) (tail : Bytes)
    (h : readPayload bs = .ok (p, tail)) :
    bs = encodePayload p ++ tail ∧ payloadAdmitted p := by
  unfold readPayload at h
  cases hf : read32 bs with
  | none => simp [hf] at h
  | some pair =>
    obtain ⟨flag, rest⟩ := pair
    simp only [hf] at h
    split at h
    · rename_i hz
      simp at h
      rcases h with ⟨rfl, rfl⟩
      exact ⟨by simpa [encodePayload, hz] using read32_exact bs flag rest hf, trivial⟩
    · split at h
      · rename_i ho
        cases hl : read32 rest with
        | none => simp [hl] at h
        | some pair =>
          obtain ⟨len, body⟩ := pair
          simp only [hl] at h
          split at h <;> try simp at h
          cases hp : Lakeport.DataCodec.parseTerm payloadLimits
              (Lakeport.DataCodec.cursor (body.take len.toNat)) with
          | error e => simp [hp] at h
          | ok pair =>
            obtain ⟨t, finish⟩ := pair
            simp only [hp] at h
            split at h <;> try simp at h
            have hempty : finish.bytes = [] := by assumption
            rcases h with ⟨rfl, rfl⟩
            obtain ⟨hd, hw, hs, image, count⟩ := Lakeport.DataCodec.parse_term_laws _ _ _ _ hp
            have hi := congrArg Lakeport.DataCodec.Cursor.bytes image
            simp [Lakeport.DataCodec.cursor, Lakeport.DataCodec.prepend, hempty] at hi
            have hlen : len.toNat = Lakeport.DataCodec.termSize t := by
              have hh := congrArg List.length hi
              simp [Lakeport.DataCodec.term_size] at hh
              omega
            refine ⟨?_, hd, hs, hw⟩
            have hfront := read32_exact bs flag rest hf
            have hsecond := read32_exact rest len body hl
            rw [hfront, hsecond]
            have hn : (Lakeport.DataCodec.termSize t).toUInt32 = len := by
              rw [← hlen]; simp [Nat.toUInt32, UInt32.ofNat_toNat]
            simp only [encodePayload, ho, hn, List.append_assoc]
            rw [← hi]
            simp
      · simp at h

def textSize (s : String) : Nat := 4 + s.utf8ByteSize

def recordSize (r : Record) : Nat :=
  16 + 4 * r.numbers.length + (r.texts.map textSize).foldl (· + ·) 0 + payloadSize r.payload

def frameSize (f : Frame) : Nat :=
  16 + (f.records.map recordSize).foldl (· + ·) 0

def encodable (f : Frame) : Bool :=
  f.records.length ≤ u32Max && frameSize f ≤ maxBytes &&
    f.records.all (fun r => r.numbers.length ≤ u32Max &&
      r.texts.length ≤ u32Max &&
      r.texts.all (fun s => s.utf8ByteSize ≤ u32Max) && decide (payloadAdmitted r.payload))

/-- Full per-record physical admission: header widths, UTF-8 spans, and payload limits.
Typed AST operations do not require this predicate. -/
def recordAdmitted (r : Record) : Prop :=
  r.numbers.length < 2 ^ 32 ∧ r.texts.length < 2 ^ 32 ∧
  (∀ s ∈ r.texts, s.utf8ByteSize < 2 ^ 32) ∧ payloadAdmitted r.payload

def encodeText (s : String) : Bytes :=
  put32 s.utf8ByteSize.toUInt32 ++ utf8 s

def encodeRecord (r : Record) : Bytes :=
  put32 r.tag ++ put32 r.numbers.length.toUInt32 ++
    r.numbers.flatMap put32 ++ put32 r.texts.length.toUInt32 ++
    r.texts.flatMap encodeText ++ encodePayload r.payload

def encodeBody (f : Frame) : Bytes :=
  put32 magic ++ put32 frameVersion ++ put32 f.schemaVersion ++
    put32 f.records.length.toUInt32 ++ f.records.flatMap encodeRecord

def encode (f : Frame) : Except Error Bytes :=
  if encodable f then .ok (encodeBody f) else .error .tooLarge

def encodeWordsTail.go : List UInt32 → List Bytes → List Bytes
  | [], acc => acc.reverse
  | x :: xs, acc => encodeWordsTail.go xs (put32 x :: acc)

def encodeWordsTail (xs : List UInt32) : Bytes :=
  (encodeWordsTail.go xs []).flatten

theorem encodeWordsTail_go_eq (xs : List UInt32) (acc : List Bytes) :
    (encodeWordsTail.go xs acc).flatten =
      acc.reverse.flatten ++ xs.flatMap put32 := by
  induction xs generalizing acc with
  | nil => simp [encodeWordsTail.go]
  | cons x xs ih =>
      rw [encodeWordsTail.go, ih]
      simp [List.reverse_cons, List.flatten_append, List.append_assoc]

theorem encodeWordsTail_eq (xs : List UInt32) :
    encodeWordsTail xs = xs.flatMap put32 := by
  simpa [encodeWordsTail] using encodeWordsTail_go_eq xs []

def encodeTextsTail.go : List String → List Bytes → List Bytes
  | [], acc => acc.reverse
  | s :: ss, acc => encodeTextsTail.go ss (encodeText s :: acc)

def encodeTextsTail (ss : List String) : Bytes :=
  (encodeTextsTail.go ss []).flatten

theorem encodeTextsTail_go_eq (ss : List String) (acc : List Bytes) :
    (encodeTextsTail.go ss acc).flatten =
      acc.reverse.flatten ++ ss.flatMap encodeText := by
  induction ss generalizing acc with
  | nil => simp [encodeTextsTail.go]
  | cons s ss ih =>
      rw [encodeTextsTail.go, ih]
      simp [List.reverse_cons, List.flatten_append, List.append_assoc]

theorem encodeTextsTail_eq (ss : List String) :
    encodeTextsTail ss = ss.flatMap encodeText := by
  simpa [encodeTextsTail] using encodeTextsTail_go_eq ss []

def encodeRecordTail (r : Record) : Bytes :=
  put32 r.tag ++ put32 r.numbers.length.toUInt32 ++
    encodeWordsTail r.numbers ++ put32 r.texts.length.toUInt32 ++
    encodeTextsTail r.texts ++ encodePayload r.payload

theorem encodeRecordTail_eq (r : Record) :
    encodeRecordTail r = encodeRecord r := by
  simp [encodeRecordTail, encodeRecord, encodeWordsTail_eq, encodeTextsTail_eq]

/-- Accumulate encoded record chunks in reverse, then flatten once. -/
def encodeRecordsTail.go : List Record → List Bytes → List Bytes
  | [], acc => acc.reverse
  | r :: rs, acc => encodeRecordsTail.go rs (encodeRecordTail r :: acc)

def encodeRecordsTail (rs : List Record) : Bytes :=
  (encodeRecordsTail.go rs []).flatten

theorem encodeRecordsTail_go_eq (rs : List Record) (acc : List Bytes) :
    (encodeRecordsTail.go rs acc).flatten =
      acc.reverse.flatten ++ rs.flatMap encodeRecord := by
  induction rs generalizing acc with
  | nil => simp [encodeRecordsTail.go]
  | cons r rs ih =>
      rw [encodeRecordsTail.go, ih]
      simp [encodeRecordTail_eq, List.reverse_cons,
        List.flatten_append, List.append_assoc]

theorem encodeRecordsTail_eq (rs : List Record) :
    encodeRecordsTail rs = rs.flatMap encodeRecord := by
  simpa [encodeRecordsTail] using encodeRecordsTail_go_eq rs []

def encodeBodyTail (f : Frame) : Bytes :=
  put32 magic ++ put32 frameVersion ++ put32 f.schemaVersion ++
    put32 f.records.length.toUInt32 ++ encodeRecordsTail f.records

def encodeTail (f : Frame) : Except Error Bytes :=
  if encodable f then .ok (encodeBodyTail f) else .error .tooLarge

theorem encodeTail_eq (f : Frame) : encodeTail f = encode f := by
  simp [encodeTail, encode, encodeBodyTail, encodeBody, encodeRecordsTail_eq]

/-- Structural parser. Count/remaining prechecks occur before each recursive list. -/
def readWords : Nat → Bytes → Option (List UInt32 × Bytes)
  | 0, bs => some ([], bs)
  | n + 1, bs => do
      let (x, rest) ← read32 bs
      let (xs, tail) ← readWords n rest
      return (x :: xs, tail)

theorem readWords_encode (xs : List UInt32) (tail : Bytes) :
    readWords xs.length (xs.flatMap put32 ++ tail) = some (xs, tail) := by
  induction xs with
  | nil => rfl
  | cons x xs ih =>
      simp [readWords, read32_put32, ih]

theorem readWords_exact (n : Nat) (bs : Bytes) (xs : List UInt32)
    (tail : Bytes) (h : readWords n bs = some (xs, tail)) :
    bs = xs.flatMap put32 ++ tail ∧ xs.length = n := by
  induction n generalizing bs xs with
  | zero =>
      simp [readWords] at h
      rcases h with ⟨rfl, rfl⟩
      simp
  | succ n ih =>
      simp only [readWords] at h
      cases hr : read32 bs with
      | none => simp [hr] at h
      | some pair =>
        obtain ⟨x, rest⟩ := pair
        simp only [hr, Option.bind_some] at h
        cases ht : readWords n rest with
        | none => simp [ht] at h
        | some pair2 =>
          obtain ⟨ys, tail2⟩ := pair2
          simp [ht] at h
          rcases h with ⟨rfl, rfl⟩
          obtain ⟨hrest, hlen⟩ := ih rest ys ht
          have hfront := read32_exact bs x rest hr
          simp [hfront, hrest, hlen]

def readWordsTail.go : Nat → Bytes → List UInt32 → Option (List UInt32 × Bytes)
  | 0, bs, acc => some (acc.reverse, bs)
  | n + 1, bs, acc =>
      match read32 bs with
      | none => none
      | some (x, rest) => readWordsTail.go n rest (x :: acc)

def readWordsTail (n : Nat) (bs : Bytes) : Option (List UInt32 × Bytes) :=
  readWordsTail.go n bs []

theorem readWordsTail_go_eq (n : Nat) (bs : Bytes) (acc : List UInt32) :
    readWordsTail.go n bs acc =
      (readWords n bs).map (fun p => (acc.reverse ++ p.1, p.2)) := by
  induction n generalizing bs acc with
  | zero => simp [readWordsTail.go, readWords]
  | succ n ih =>
      simp only [readWordsTail.go, readWords]
      cases hr : read32 bs with
      | none => simp [hr]
      | some p =>
        obtain ⟨x, rest⟩ := p
        simp only [hr]
        rw [ih]
        cases ht : readWords n rest with
        | none => simp [ht]
        | some p2 =>
          obtain ⟨xs, tail⟩ := p2
          simp [ht, List.reverse_cons, List.append_assoc]

theorem readWordsTail_eq (n : Nat) (bs : Bytes) :
    readWordsTail n bs = readWords n bs := by
  have h := readWordsTail_go_eq n bs []
  cases hr : readWords n bs with
  | none => simpa [readWordsTail, hr] using h
  | some p =>
    obtain ⟨xs, tail⟩ := p
    simpa [readWordsTail, hr] using h

def readText (bs : Bytes) : Except Error (String × Bytes) := do
  let some (len, rest) := read32 bs | .error .truncated
  if len.toNat > rest.length then .error .truncated
  else
    let payload := rest.take len.toNat
    let tail := rest.drop len.toNat
    match parseUTF8 payload with
    | none => .error .malformedUTF8
    | some s => .ok (s, tail)

theorem readText_encode (s : String) (tail : Bytes)
    (h : s.utf8ByteSize < 2 ^ 32) :
    readText (encodeText s ++ tail) = .ok (s, tail) := by
  unfold readText encodeText
  rw [List.append_assoc, read32_put32]
  simp only [bind, Except.bind]
  have hn : s.utf8ByteSize.toUInt32.toNat = s.utf8ByteSize :=
    nat_toUInt32_round _ h
  have hl : (utf8 s).length = s.utf8ByteSize := utf8_length s
  simp [hn, hl, List.take_append_of_le_length, List.drop_append,
    parseUTF8_utf8]

theorem readText_exact (bs : Bytes) (s : String) (tail : Bytes)
    (h : readText bs = .ok (s, tail)) :
    bs = encodeText s ++ tail := by
  unfold readText at h
  cases hr : read32 bs with
  | none => simp [hr] at h
  | some pair =>
    obtain ⟨len, rest⟩ := pair
    simp only [hr] at h
    split at h <;> try simp at h
    cases ht : parseUTF8 (rest.take len.toNat) with
    | none => simp [ht] at h
    | some value =>
      simp [ht] at h
      rcases h with ⟨rfl, rfl⟩
      have hp := utf8_parseUTF8 (rest.take len.toNat) value ht
      have hs : (rest.take len.toNat).length = len.toNat := by
        simp
        omega
      have hlen : value.utf8ByteSize = len.toNat := by
        rw [← utf8_length, hp, hs]
      have hfront := read32_exact bs len rest hr
      calc
        bs = put32 len ++ rest := hfront
        _ = put32 len ++ (rest.take len.toNat ++ rest.drop len.toNat) := by
          simp [List.take_append_drop]
        _ = put32 len ++ (utf8 value ++ rest.drop len.toNat) := by rw [hp]
        _ = encodeText value ++ rest.drop len.toNat := by
          simp [encodeText, hlen, Nat.toUInt32, UInt32.ofNat_toNat, List.append_assoc]

theorem readText_size (bs : Bytes) (s : String) (tail : Bytes)
    (h : readText bs = .ok (s, tail)) : s.utf8ByteSize < 2 ^ 32 := by
  unfold readText at h
  cases hr : read32 bs with
  | none => simp [hr] at h
  | some pair =>
    obtain ⟨len, rest⟩ := pair
    simp only [hr] at h
    split at h <;> try simp at h
    cases ht : parseUTF8 (rest.take len.toNat) with
    | none => simp [ht] at h
    | some value =>
      simp [ht] at h
      rcases h with ⟨rfl, rfl⟩
      have hp := utf8_parseUTF8 (rest.take len.toNat) value ht
      have hs : (rest.take len.toNat).length = len.toNat := by
        simp
        omega
      have hlen : value.utf8ByteSize = len.toNat := by
        rw [← utf8_length, hp, hs]
      rw [hlen]
      exact UInt32.toNat_lt len

/-- A counted variant avoids scanning the unread suffix for its length. -/
def readTextCount (bs : Bytes) (remaining : Nat) :
    Except Error (String × Bytes × Nat) := do
  let some (len, rest) := read32 bs | .error .truncated
  if len.toNat > remaining - 4 then .error .truncated
  else
    let payload := rest.take len.toNat
    let tail := rest.drop len.toNat
    match parseUTF8 payload with
    | none => .error .malformedUTF8
    | some s => .ok (s, tail, remaining - 4 - len.toNat)

theorem readTextCount_eq (bs : Bytes) :
    readTextCount bs bs.length =
      (readText bs).map (fun p => (p.1, p.2, p.2.length)) := by
  unfold readTextCount readText
  cases hr : read32 bs with
  | none => simp [hr, Except.map]
  | some p =>
    obtain ⟨len, rest⟩ := p
    have hsize : bs.length = 4 + rest.length := by
      have hh := read32_exact bs len rest hr
      simp [hh, put32]
      omega
    simp only [hr]
    by_cases hb : len.toNat > rest.length
    · have hc : len.toNat > bs.length - 4 := by omega
      simp [hb, hc, Except.map]
    · have hc : ¬ len.toNat > bs.length - 4 := by omega
      simp only [hb, hc, ite_false]
      cases hp : parseUTF8 (rest.take len.toNat) with
      | none => simp [hp, Except.map]
      | some s =>
        simp [hp, Except.map]
        have htail : (rest.drop len.toNat).length =
            bs.length - 4 - len.toNat := by
          simp [List.length_drop]
          omega
        omega

def readTexts : Nat → Bytes → Except Error (List String × Bytes)
  | 0, bs => .ok ([], bs)
  | n + 1, bs =>
      match readText bs with
      | .error e => .error e
      | .ok (s, rest) =>
          match readTexts n rest with
          | .error e => .error e
          | .ok (ss, tail) => .ok (s :: ss, tail)

theorem readTexts_encode (ss : List String) (tail : Bytes)
    (h : ∀ s ∈ ss, s.utf8ByteSize < 2 ^ 32) :
    readTexts ss.length (ss.flatMap encodeText ++ tail) = .ok (ss, tail) := by
  induction ss with
  | nil => rfl
  | cons s ss ih =>
      have hs := h s (by simp)
      have ht : ∀ t ∈ ss, t.utf8ByteSize < 2 ^ 32 := by
        intro t hm
        exact h t (by simp [hm])
      simp [readTexts, readText_encode s _ hs, ih ht]

theorem readTexts_exact (n : Nat) (bs : Bytes) (ss : List String)
    (tail : Bytes) (h : readTexts n bs = .ok (ss, tail)) :
    bs = ss.flatMap encodeText ++ tail ∧ ss.length = n := by
  induction n generalizing bs ss with
  | zero =>
      simp [readTexts] at h
      rcases h with ⟨rfl, rfl⟩
      simp
  | succ n ih =>
      simp only [readTexts] at h
      cases hr : readText bs with
      | error reason => simp [hr] at h
      | ok pair =>
        obtain ⟨s, rest⟩ := pair
        simp only [hr] at h
        cases ht : readTexts n rest with
        | error reason => simp [ht] at h
        | ok pair2 =>
          obtain ⟨ys, tail2⟩ := pair2
          simp [ht] at h
          rcases h with ⟨rfl, rfl⟩
          obtain ⟨hrest, hlen⟩ := ih rest ys ht
          have hfront := readText_exact bs s rest hr
          simp [hfront, hrest, hlen]

theorem readTexts_sizes (n : Nat) (bs : Bytes) (ss : List String)
    (tail : Bytes) (h : readTexts n bs = .ok (ss, tail)) :
    ∀ s ∈ ss, s.utf8ByteSize < 2 ^ 32 := by
  induction n generalizing bs ss with
  | zero =>
      simp [readTexts] at h
      rcases h with ⟨rfl, rfl⟩
      simp
  | succ n ih =>
      simp only [readTexts] at h
      cases hr : readText bs with
      | error reason => simp [hr] at h
      | ok pair =>
        obtain ⟨s, rest⟩ := pair
        simp only [hr] at h
        cases ht : readTexts n rest with
        | error reason => simp [ht] at h
        | ok pair2 =>
          obtain ⟨ys, tail2⟩ := pair2
          simp [ht] at h
          rcases h with ⟨rfl, rfl⟩
          intro x hx
          simp at hx
          rcases hx with rfl | hx
          · exact readText_size bs x rest hr
          · exact ih rest ys ht x hx

/-- Tail-recursive text reader with a cached unread byte count. -/
def readTextsCount.go : Nat → Bytes → Nat → List String →
    Except Error (List String × Bytes × Nat)
  | 0, bs, remaining, acc => .ok (acc.reverse, bs, remaining)
  | n + 1, bs, remaining, acc =>
      match readTextCount bs remaining with
      | .error e => .error e
      | .ok (s, rest, after) => readTextsCount.go n rest after (s :: acc)

def readTextsCount (n : Nat) (bs : Bytes) (remaining : Nat) :
    Except Error (List String × Bytes × Nat) :=
  readTextsCount.go n bs remaining []

theorem readTextsCount_go_eq (n : Nat) (bs : Bytes) (acc : List String) :
    readTextsCount.go n bs bs.length acc =
      (readTexts n bs).map (fun p => (acc.reverse ++ p.1, p.2, p.2.length)) := by
  induction n generalizing bs acc with
  | zero => simp [readTextsCount.go, readTexts, Except.map]
  | succ n ih =>
      simp only [readTextsCount.go, readTexts]
      rw [readTextCount_eq]
      cases hr : readText bs with
      | error e => simp [hr, Except.map]
      | ok p =>
        obtain ⟨s, rest⟩ := p
        simp only [hr, Except.map]
        rw [ih]
        cases ht : readTexts n rest with
        | error e => simp [ht, Except.map]
        | ok p2 =>
          obtain ⟨ss, tail⟩ := p2
          simp [ht, Except.map, List.reverse_cons, List.append_assoc]

theorem readTextsCount_eq (n : Nat) (bs : Bytes) :
    readTextsCount n bs bs.length =
      (readTexts n bs).map (fun p => (p.1, p.2, p.2.length)) := by
  simpa [readTextsCount] using readTextsCount_go_eq n bs []

theorem encodeText_length (s : String) :
    (encodeText s).length = textSize s := by
  simp [encodeText, textSize, put32, utf8_length]
  omega

theorem words_length (xs : List UInt32) :
    (xs.flatMap put32).length = 4 * xs.length := by
  induction xs with
  | nil => rfl
  | cons x xs ih => simp [put32, ih, Nat.mul_add, Nat.add_comm] <;> omega

theorem foldl_add_init (xs : List Nat) (start : Nat) :
    xs.foldl (· + ·) start = start + xs.foldl (· + ·) 0 := by
  induction xs generalizing start with
  | nil => simp
  | cons x xs ih =>
      simp only [List.foldl_cons]
      rw [ih (start + x)]
      simp only [Nat.zero_add]
      rw [ih x]
      omega

theorem texts_length (ss : List String) :
    (ss.flatMap encodeText).length = (ss.map textSize).foldl (· + ·) 0 := by
  induction ss with
  | nil => rfl
  | cons s ss ih =>
      simp only [List.flatMap_cons, List.length_append, encodeText_length, ih,
        List.map_cons, List.foldl_cons]
      simpa using (foldl_add_init (ss.map textSize) (textSize s)).symm

theorem texts_min_length (ss : List String) :
    4 * ss.length ≤ (ss.flatMap encodeText).length := by
  induction ss with
  | nil => simp
  | cons s ss ih =>
      simp only [List.flatMap_cons, List.length_append, List.length_cons,
        encodeText_length, textSize]
      omega

theorem encodeRecord_length (r : Record) :
    (encodeRecord r).length = recordSize r := by
  simp only [encodeRecord, List.length_append]
  rw [words_length, texts_length, encodePayload_length]
  simp [recordSize, put32]
  omega

theorem encodeRecord_min_length (r : Record) :
    16 ≤ (encodeRecord r).length := by
  rw [encodeRecord_length]
  simp [recordSize]
  omega

def readRecord (bs : Bytes) : Except Error (Record × Bytes) := do
  let some (tag, afterTag) := read32 bs | .error .truncated
  let some (nNum, afterCount) := read32 afterTag | .error .truncated
  if nNum.toNat * 4 + 4 > afterCount.length then .error .impossibleCount
  else
    let some (numbers, afterNumbers) := readWords nNum.toNat afterCount
      | .error .truncated
    let some (nText, afterTextCount) := read32 afterNumbers | .error .truncated
    if nText.toNat * 4 > afterTextCount.length then .error .impossibleCount
    else
      let (texts, tail) ← readTexts nText.toNat afterTextCount
      let (payload, finish) ← readPayload tail
      return (⟨tag, numbers, texts, payload⟩, finish)

theorem readRecord_encode_admitted (r : Record) (tail : Bytes)
    (hn : r.numbers.length < 2 ^ 32)
    (ht : r.texts.length < 2 ^ 32)
    (hs : ∀ s ∈ r.texts, s.utf8ByteSize < 2 ^ 32)
    (hp : payloadAdmitted r.payload) :
    readRecord (encodeRecord r ++ tail) = .ok (r, tail) := by
  have hnum : r.numbers.length.toUInt32.toNat = r.numbers.length :=
    nat_toUInt32_round _ hn
  have htext : r.texts.length.toUInt32.toNat = r.texts.length :=
    nat_toUInt32_round _ ht
  have hnumPre : r.numbers.length * 4 + 4 ≤
      (r.numbers.flatMap put32 ++ put32 r.texts.length.toUInt32 ++
        r.texts.flatMap encodeText ++ (encodePayload r.payload ++ tail)).length := by
    simp only [List.length_append, words_length]
    simp [put32]
    omega
  have htextPre : r.texts.length * 4 ≤
      (r.texts.flatMap encodeText ++ (encodePayload r.payload ++ tail)).length := by
    simp only [List.length_append]
    have hh := texts_min_length r.texts
    omega
  unfold readRecord encodeRecord
  simp only [List.append_assoc, read32_put32, hnum, htext,
    readWords_encode, readTexts_encode r.texts (encodePayload r.payload ++ tail) hs]
  have h1 : ¬ r.numbers.length * 4 + 4 >
      (r.numbers.flatMap put32 ++
        (put32 r.texts.length.toUInt32 ++ (r.texts.flatMap encodeText ++ (encodePayload r.payload ++ tail)))).length := by
    have hp : r.numbers.length * 4 + 4 ≤
      (r.numbers.flatMap put32 ++
        (put32 r.texts.length.toUInt32 ++ (r.texts.flatMap encodeText ++ (encodePayload r.payload ++ tail)))).length := by
      simpa [List.append_assoc] using hnumPre
    omega
  have h2 : ¬ r.texts.length * 4 >
      (r.texts.flatMap encodeText ++ (encodePayload r.payload ++ tail)).length := by omega
  simp only [h1, h2, ite_false]
  simp [readPayload_encode r.payload tail hp]

theorem readRecord_encode_physical (r : Record) (tail : Bytes)
    (h : recordAdmitted r) :
    readRecord (encodeRecord r ++ tail) = .ok (r, tail) :=
  readRecord_encode_admitted r tail h.1 h.2.1 h.2.2.1 h.2.2.2

/-- The original helper domain is exactly tag/numbers/texts, embedded with payload none.
No payload admission premise is added to that domain. -/
theorem readRecord_encode (tag : UInt32) (numbers : List UInt32) (texts : List String)
    (tail : Bytes) (hn : numbers.length < 2 ^ 32) (ht : texts.length < 2 ^ 32)
    (hs : ∀ s ∈ texts, s.utf8ByteSize < 2 ^ 32) :
    readRecord (encodeRecord ⟨tag, numbers, texts, none⟩ ++ tail) =
      .ok (⟨tag, numbers, texts, none⟩, tail) :=
  readRecord_encode_admitted _ tail hn ht hs trivial

theorem readRecord_exact (bs : Bytes) (r : Record) (tail : Bytes)
    (h : readRecord bs = .ok (r, tail)) :
    bs = encodeRecord r ++ tail := by
  unfold readRecord at h
  cases htag : read32 bs with
  | none => simp [htag] at h
  | some p =>
    obtain ⟨tag, afterTag⟩ := p
    simp only [htag] at h
    cases hnum : read32 afterTag with
    | none => simp [hnum] at h
    | some p =>
      obtain ⟨nNum, afterCount⟩ := p
      simp only [hnum] at h
      split at h <;> try simp at h
      cases hwords : readWords nNum.toNat afterCount with
      | none => simp [hwords] at h
      | some p =>
        obtain ⟨numbers, afterNumbers⟩ := p
        simp only [hwords] at h
        cases htext : read32 afterNumbers with
        | none => simp [htext] at h
        | some p =>
          obtain ⟨nText, afterTextCount⟩ := p
          simp only [htext] at h
          split at h <;> try simp at h
          cases htexts : readTexts nText.toNat afterTextCount with
          | error e => simp [htexts, Functor.map, Except.map] at h
          | ok p =>
            obtain ⟨texts, tail2⟩ := p
            simp only [htexts, Except.bind] at h
            cases hp : readPayload tail2 with
            | error e => simp [hp] at h
            | ok pair =>
              obtain ⟨payload, finish⟩ := pair
              simp [hp] at h
              rcases h with ⟨rfl, rfl⟩
              obtain ⟨hwordsExact, hwordsLen⟩ :=
                readWords_exact _ _ _ _ hwords
              obtain ⟨htextsExact, htextsLen⟩ :=
                readTexts_exact _ _ _ _ htexts
              have htagExact := read32_exact bs tag afterTag htag
              have hnumExact := read32_exact afterTag nNum afterCount hnum
              have htextExact := read32_exact afterNumbers nText afterTextCount htext
              have hpay := (readPayload_laws _ _ _ hp).1
              simp [hpay, htagExact, hnumExact, hwordsExact, htextExact,
                htextsExact, encodeRecord, hwordsLen, htextsLen,
                Nat.toUInt32, UInt32.ofNat_toNat, List.append_assoc]

theorem readRecord_bounds (bs : Bytes) (r : Record) (tail : Bytes)
    (h : readRecord bs = .ok (r, tail)) :
    r.numbers.length < 2 ^ 32 ∧ r.texts.length < 2 ^ 32 ∧
      ∀ s ∈ r.texts, s.utf8ByteSize < 2 ^ 32 := by
  unfold readRecord at h
  cases htag : read32 bs with
  | none => simp [htag] at h
  | some p =>
    obtain ⟨tag, afterTag⟩ := p
    simp only [htag] at h
    cases hnum : read32 afterTag with
    | none => simp [hnum] at h
    | some p =>
      obtain ⟨nNum, afterCount⟩ := p
      simp only [hnum] at h
      split at h <;> try simp at h
      cases hwords : readWords nNum.toNat afterCount with
      | none => simp [hwords] at h
      | some p =>
        obtain ⟨numbers, afterNumbers⟩ := p
        simp only [hwords] at h
        cases htext : read32 afterNumbers with
        | none => simp [htext] at h
        | some p =>
          obtain ⟨nText, afterTextCount⟩ := p
          simp only [htext] at h
          split at h <;> try simp at h
          cases htexts : readTexts nText.toNat afterTextCount with
          | error e => simp [htexts, Functor.map, Except.map] at h
          | ok p =>
            obtain ⟨texts, tail2⟩ := p
            simp only [htexts, Except.bind] at h
            cases hp : readPayload tail2 with
            | error e => simp [hp] at h
            | ok pair =>
              obtain ⟨payload, finish⟩ := pair
              simp [hp] at h
              rcases h with ⟨rfl, rfl⟩
              have hn := (readWords_exact _ _ _ _ hwords).2
              have ht := (readTexts_exact _ _ _ _ htexts).2
              refine ⟨?_, ?_, readTexts_sizes _ _ _ _ htexts⟩
              · rw [hn]; exact UInt32.toNat_lt nNum
              · rw [ht]; exact UInt32.toNat_lt nText

theorem readRecord_payload (bs : Bytes) (r : Record) (tail : Bytes)
    (h : readRecord bs = .ok (r, tail)) :
    payloadAdmitted r.payload := by
  unfold readRecord at h
  cases htag : read32 bs with
  | none => simp [htag] at h
  | some p =>
    obtain ⟨tag, afterTag⟩ := p
    simp only [htag] at h
    cases hnum : read32 afterTag with
    | none => simp [hnum] at h
    | some p =>
      obtain ⟨nNum, afterCount⟩ := p
      simp only [hnum] at h
      split at h <;> try simp at h
      cases hwords : readWords nNum.toNat afterCount with
      | none => simp [hwords] at h
      | some p =>
        obtain ⟨numbers, afterNumbers⟩ := p
        simp only [hwords] at h
        cases htext : read32 afterNumbers with
        | none => simp [htext] at h
        | some p =>
          obtain ⟨nText, afterTextCount⟩ := p
          simp only [htext] at h
          split at h <;> try simp at h
          cases htexts : readTexts nText.toNat afterTextCount with
          | error e => simp [htexts, Functor.map, Except.map] at h
          | ok p =>
            obtain ⟨texts, tail2⟩ := p
            simp only [htexts, Except.bind] at h
            cases hp : readPayload tail2 with
            | error e => simp [hp] at h
            | ok pair =>
              obtain ⟨payload, finish⟩ := pair
              simp [hp] at h
              rcases h with ⟨rfl, rfl⟩
              exact (readPayload_laws _ _ _ hp).2

/-- Record reader carrying the exact unread length through both count gates. -/
def readRecordCount (bs : Bytes) (remaining : Nat) :
    Except Error (Record × Bytes × Nat) := do
  let some (tag, afterTag) := read32 bs | .error .truncated
  let some (nNum, afterCount) := read32 afterTag | .error .truncated
  if nNum.toNat * 4 + 4 > remaining - 8 then .error .impossibleCount
  else
    let some (numbers, afterNumbers) := readWordsTail nNum.toNat afterCount
      | .error .truncated
    let some (nText, afterTextCount) := read32 afterNumbers | .error .truncated
    let afterHeader := remaining - 12 - nNum.toNat * 4
    if nText.toNat * 4 > afterHeader then .error .impossibleCount
    else
      let (texts, tail, after) ← readTextsCount nText.toNat afterTextCount afterHeader
      let (payload, finish) ← readPayload tail
      return (⟨tag, numbers, texts, payload⟩, finish, finish.length)

theorem readRecordCount_eq (bs : Bytes) :
    readRecordCount bs bs.length =
      (readRecord bs).map (fun p => (p.1, p.2, p.2.length)) := by
  unfold readRecordCount readRecord
  simp only [readWordsTail_eq]
  cases ht : read32 bs with
  | none => simp [ht, Except.map]
  | some p =>
    obtain ⟨tag, afterTag⟩ := p
    have htagLen : bs.length = 4 + afterTag.length := by
      have hh := read32_exact bs tag afterTag ht
      simp [hh, put32]; omega
    simp only [ht]
    cases hn : read32 afterTag with
    | none => simp [hn, Except.map]
    | some p =>
      obtain ⟨nNum, afterCount⟩ := p
      have hnumLen : afterTag.length = 4 + afterCount.length := by
        have hh := read32_exact afterTag nNum afterCount hn
        simp [hh, put32]; omega
      simp only [hn]
      have hpre : nNum.toNat * 4 + 4 > bs.length - 8 ↔
          nNum.toNat * 4 + 4 > afterCount.length := by omega
      simp only [hpre]
      by_cases hb : nNum.toNat * 4 + 4 > afterCount.length
      · simp [hb, Except.map]
      · simp only [hb, ite_false]
        cases hw : readWords nNum.toNat afterCount with
        | none => simp [hw, Except.map]
        | some p =>
          obtain ⟨numbers, afterNumbers⟩ := p
          have hwords := readWords_exact _ _ _ _ hw
          have hwordLen : afterCount.length =
              4 * nNum.toNat + afterNumbers.length := by
            have henc := congrArg List.length hwords.1
            rw [List.length_append, words_length, hwords.2] at henc
            omega
          simp only [hw]
          cases hx : read32 afterNumbers with
          | none => simp [hx, Except.map]
          | some p =>
            obtain ⟨nText, afterTextCount⟩ := p
            have htextLen : afterNumbers.length = 4 + afterTextCount.length := by
              have hh := read32_exact afterNumbers nText afterTextCount hx
              simp [hh, put32]; omega
            simp only [hx]
            have hpre2 : nText.toNat * 4 >
                bs.length - 12 - nNum.toNat * 4 ↔
                nText.toNat * 4 > afterTextCount.length := by omega
            simp only [hpre2]
            by_cases hb2 : nText.toNat * 4 > afterTextCount.length
            · simp [hb2, Except.map]
            · simp only [hb2, ite_false]
              have hrem : bs.length - 12 - nNum.toNat * 4 =
                  afterTextCount.length := by omega
              rw [hrem]
              rw [readTextsCount_eq]
              cases hs : readTexts nText.toNat afterTextCount with
              | error e => simp [hs, Except.map, bind, Except.bind]
              | ok p =>
                obtain ⟨texts, tail⟩ := p
                simp only [hs, Except.map, bind, Except.bind]
                cases hp : readPayload tail with
                | error e => simp [hp]
                | ok pair =>
                  obtain ⟨payload, finish⟩ := pair
                  simp [hp, Except.map]

def readRecords : Nat → Bytes → Except Error (List Record × Bytes)
  | 0, bs => .ok ([], bs)
  | n + 1, bs =>
      match readRecord bs with
      | .error e => .error e
      | .ok (r, rest) =>
          match readRecords n rest with
          | .error e => .error e
          | .ok (rs, tail) => .ok (r :: rs, tail)

theorem readRecords_encode_admitted (rs : List Record) (tail : Bytes)
    (h : ∀ r ∈ rs,
      r.numbers.length < 2 ^ 32 ∧ r.texts.length < 2 ^ 32 ∧
      (∀ s ∈ r.texts, s.utf8ByteSize < 2 ^ 32) ∧ payloadAdmitted r.payload) :
    readRecords rs.length (rs.flatMap encodeRecord ++ tail) = .ok (rs, tail) := by
  induction rs with
  | nil => rfl
  | cons r rs ih =>
      have hr := h r (by simp)
      have ht : ∀ x ∈ rs,
          x.numbers.length < 2 ^ 32 ∧ x.texts.length < 2 ^ 32 ∧
          (∀ s ∈ x.texts, s.utf8ByteSize < 2 ^ 32) ∧ payloadAdmitted x.payload := by
        intro x hx
        exact h x (by simp [hx])
      simp [readRecords, readRecord_encode_admitted r _ hr.1 hr.2.1 hr.2.2.1 hr.2.2.2, ih ht]

/-- Original payload-free list domain, represented without any legacy production codec. -/
theorem readRecords_encode (rs : List (UInt32 × List UInt32 × List String)) (tail : Bytes)
    (h : ∀ r ∈ rs, r.2.1.length < 2 ^ 32 ∧ r.2.2.length < 2 ^ 32 ∧
      ∀ s ∈ r.2.2, s.utf8ByteSize < 2 ^ 32) :
    let records := rs.map (fun r => (⟨r.1, r.2.1, r.2.2, none⟩ : Record))
    readRecords records.length (records.flatMap encodeRecord ++ tail) = .ok (records, tail) := by
  apply readRecords_encode_admitted
  intro r hr
  obtain ⟨x, hx, rfl⟩ := List.mem_map.mp hr
  obtain ⟨hn, ht, hs⟩ := h x hx
  exact ⟨hn, ht, hs, trivial⟩

theorem readRecords_exact (n : Nat) (bs : Bytes) (rs : List Record)
    (tail : Bytes) (h : readRecords n bs = .ok (rs, tail)) :
    bs = rs.flatMap encodeRecord ++ tail ∧ rs.length = n := by
  induction n generalizing bs rs with
  | zero =>
      simp [readRecords] at h
      rcases h with ⟨rfl, rfl⟩
      simp
  | succ n ih =>
      simp only [readRecords] at h
      cases hr : readRecord bs with
      | error reason => simp [hr] at h
      | ok pair =>
        obtain ⟨r, rest⟩ := pair
        simp only [hr] at h
        cases ht : readRecords n rest with
        | error reason => simp [ht] at h
        | ok pair2 =>
          obtain ⟨ys, tail2⟩ := pair2
          simp [ht] at h
          rcases h with ⟨rfl, rfl⟩
          obtain ⟨hrest, hlen⟩ := ih rest ys ht
          have hfront := readRecord_exact bs r rest hr
          simp [hfront, hrest, hlen]

theorem readRecords_bounds (n : Nat) (bs : Bytes) (rs : List Record)
    (tail : Bytes) (h : readRecords n bs = .ok (rs, tail)) :
    ∀ r ∈ rs, r.numbers.length < 2 ^ 32 ∧ r.texts.length < 2 ^ 32 ∧
      ∀ s ∈ r.texts, s.utf8ByteSize < 2 ^ 32 := by
  induction n generalizing bs rs with
  | zero =>
      simp [readRecords] at h
      rcases h with ⟨rfl, rfl⟩
      simp
  | succ n ih =>
      simp only [readRecords] at h
      cases hr : readRecord bs with
      | error reason => simp [hr] at h
      | ok pair =>
        obtain ⟨r, rest⟩ := pair
        simp only [hr] at h
        cases ht : readRecords n rest with
        | error reason => simp [ht] at h
        | ok pair2 =>
          obtain ⟨ys, tail2⟩ := pair2
          simp [ht] at h
          rcases h with ⟨rfl, rfl⟩
          intro x hx
          simp at hx
          rcases hx with rfl | hx
          · exact readRecord_bounds bs x rest hr
          · exact ih rest ys ht x hx

theorem readRecords_payload (n : Nat) (bs : Bytes) (rs : List Record)
    (tail : Bytes) (h : readRecords n bs = .ok (rs, tail)) :
    ∀ r ∈ rs, payloadAdmitted r.payload := by
  induction n generalizing bs rs with
  | zero =>
      simp [readRecords] at h
      rcases h with ⟨rfl, rfl⟩
      simp
  | succ n ih =>
      simp only [readRecords] at h
      cases hr : readRecord bs with
      | error reason => simp [hr] at h
      | ok pair =>
        obtain ⟨r, rest⟩ := pair
        simp only [hr] at h
        cases ht : readRecords n rest with
        | error reason => simp [ht] at h
        | ok pair2 =>
          obtain ⟨ys, tail2⟩ := pair2
          simp [ht] at h
          rcases h with ⟨rfl, rfl⟩
          intro x hx
          simp at hx
          rcases hx with rfl | hx
          · exact readRecord_payload bs x rest hr
          · exact ih rest ys ht x hx

/-- Tail-recursive executable record reader; the accumulator is reversed. -/
def readRecordsTail.go : Nat → Bytes → List Record →
    Except Error (List Record × Bytes)
  | 0, bs, acc => .ok (acc.reverse, bs)
  | n + 1, bs, acc =>
      match readRecord bs with
      | .error e => .error e
      | .ok (r, rest) => readRecordsTail.go n rest (r :: acc)

def readRecordsTail (n : Nat) (bs : Bytes) :
    Except Error (List Record × Bytes) :=
  readRecordsTail.go n bs []

theorem readRecordsTail_go_eq (n : Nat) (bs : Bytes) (acc : List Record) :
    readRecordsTail.go n bs acc =
      (readRecords n bs).map (fun p => (acc.reverse ++ p.1, p.2)) := by
  induction n generalizing bs acc with
  | zero => simp [readRecordsTail.go, readRecords, Except.map]
  | succ n ih =>
      simp only [readRecordsTail.go, readRecords]
      cases hr : readRecord bs with
      | error e => simp [hr, Except.map]
      | ok p =>
        obtain ⟨r, rest⟩ := p
        simp only [hr]
        rw [ih]
        cases ht : readRecords n rest with
        | error e => simp [ht, Except.map]
        | ok p2 =>
          obtain ⟨rs, tail⟩ := p2
          simp [ht, Except.map, List.reverse_cons, List.append_assoc]

theorem readRecordsTail_eq (n : Nat) (bs : Bytes) :
    readRecordsTail n bs = readRecords n bs := by
  have h := readRecordsTail_go_eq n bs []
  cases hr : readRecords n bs with
  | error e => simpa [readRecordsTail, hr, Except.map] using h
  | ok p =>
    obtain ⟨rs, tail⟩ := p
    simpa [readRecordsTail, hr, Except.map] using h

/-- Tail-recursive record reader whose running byte count is exactly the suffix length. -/
def readRecordsCount.go : Nat → Bytes → Nat → List Record →
    Except Error (List Record × Bytes × Nat)
  | 0, bs, remaining, acc => .ok (acc.reverse, bs, remaining)
  | n + 1, bs, remaining, acc =>
      match readRecordCount bs remaining with
      | .error e => .error e
      | .ok (r, rest, after) => readRecordsCount.go n rest after (r :: acc)

def readRecordsCount (n : Nat) (bs : Bytes) (remaining : Nat) :
    Except Error (List Record × Bytes × Nat) :=
  readRecordsCount.go n bs remaining []

theorem readRecordsCount_go_eq (n : Nat) (bs : Bytes) (acc : List Record) :
    readRecordsCount.go n bs bs.length acc =
      (readRecords n bs).map (fun p => (acc.reverse ++ p.1, p.2, p.2.length)) := by
  induction n generalizing bs acc with
  | zero => simp [readRecordsCount.go, readRecords, Except.map]
  | succ n ih =>
      simp only [readRecordsCount.go, readRecords]
      rw [readRecordCount_eq]
      cases hr : readRecord bs with
      | error e => simp [hr, Except.map]
      | ok p =>
        obtain ⟨r, rest⟩ := p
        simp only [hr, Except.map]
        rw [ih]
        cases ht : readRecords n rest with
        | error e => simp [ht, Except.map]
        | ok p2 =>
          obtain ⟨rs, tail⟩ := p2
          simp [ht, Except.map, List.reverse_cons, List.append_assoc]

theorem readRecordsCount_eq (n : Nat) (bs : Bytes) :
    readRecordsCount n bs bs.length =
      (readRecords n bs).map (fun p => (p.1, p.2, p.2.length)) := by
  simpa [readRecordsCount] using readRecordsCount_go_eq n bs []

theorem records_min_length (rs : List Record) :
    16 * rs.length ≤ (rs.flatMap encodeRecord).length := by
  induction rs with
  | nil => simp
  | cons r rs ih =>
      simp only [List.flatMap_cons, List.length_append, List.length_cons]
      have hr := encodeRecord_min_length r
      omega

theorem records_length (rs : List Record) :
    (rs.flatMap encodeRecord).length =
      (rs.map recordSize).foldl (· + ·) 0 := by
  induction rs with
  | nil => rfl
  | cons r rs ih =>
      simp only [List.flatMap_cons, List.length_append, encodeRecord_length,
        ih, List.map_cons, List.foldl_cons]
      simpa using (foldl_add_init (rs.map recordSize) (recordSize r)).symm

theorem encodeBody_length (f : Frame) :
    (encodeBody f).length = frameSize f := by
  simp only [encodeBody, List.length_append, records_length]
  simp [frameSize, put32]

theorem encodable_bounds (f : Frame) (h : encodable f = true) :
    f.records.length < 2 ^ 32 ∧ frameSize f ≤ maxBytes ∧
    ∀ r ∈ f.records,
      r.numbers.length < 2 ^ 32 ∧ r.texts.length < 2 ^ 32 ∧
      ∀ s ∈ r.texts, s.utf8ByteSize < 2 ^ 32 := by
  simp only [encodable, Bool.and_eq_true, decide_eq_true_eq] at h
  rcases h with ⟨⟨hcount, hsize⟩, hrecords⟩
  refine ⟨by simp [u32Max] at hcount; omega, hsize, ?_⟩
  intro r hr
  have hrec := (List.all_eq_true.mp hrecords) r hr
  simp only [Bool.and_eq_true, decide_eq_true_eq] at hrec
  rcases hrec with ⟨⟨⟨hn, ht⟩, hs⟩, _hp⟩
  refine ⟨by simp [u32Max] at hn; omega,
    by simp [u32Max] at ht; omega, ?_⟩
  intro str hm
  have hstr := (List.all_eq_true.mp hs) str hm
  simp only [decide_eq_true_eq] at hstr
  unfold u32Max at hstr
  omega

theorem encodable_payload (f : Frame) (h : encodable f = true) :
    ∀ r ∈ f.records, payloadAdmitted r.payload := by
  simp only [encodable, Bool.and_eq_true, decide_eq_true_eq] at h
  intro r hr
  have hh := List.all_eq_true.mp h.2 r hr
  simp only [Bool.and_eq_true, decide_eq_true_eq] at hh
  exact hh.2

/-- Refusal is productive even for AST values that cannot enter physical framing. -/
theorem encode_refuses_payload (f : Frame) (r : Record) (hr : r ∈ f.records)
    (invalid : ¬ payloadAdmitted r.payload) : encode f = .error .tooLarge := by
  have hn : encodable f ≠ true := by
    intro h
    exact invalid (encodable_payload f h r hr)
  simp [encode, hn]

theorem encode_refuses_depth (tag : UInt32) (t : Lakeport.Signals.Term)
    (deep : 512 < Lakeport.DataCodec.termDepth t) :
    encode ⟨0, [⟨tag, [], [], some t⟩]⟩ = .error .tooLarge := by
  apply encode_refuses_payload _ ⟨tag, [], [], some t⟩ (by simp)
  simp only [payloadAdmitted]
  omega

theorem encode_refuses_payload_size (tag : UInt32) (t : Lakeport.Signals.Term)
    (large : maxBytes < Lakeport.DataCodec.termSize t) :
    encode ⟨0, [⟨tag, [], [], some t⟩]⟩ = .error .tooLarge := by
  apply encode_refuses_payload _ ⟨tag, [], [], some t⟩ (by simp)
  simp only [payloadAdmitted]
  omega

theorem encode_refuses_payload_width (tag : UInt32) (t : Lakeport.Signals.Term)
    (wide : maxBytes < Lakeport.DataCodec.termWidth t) :
    encode ⟨0, [⟨tag, [], [], some t⟩]⟩ = .error .tooLarge := by
  apply encode_refuses_payload _ ⟨tag, [], [], some t⟩ (by simp)
  simp only [payloadAdmitted]
  omega

def decode (bs : Bytes) : Except Error Frame := do
  if bs.length > maxBytes then .error .tooLarge else
  let some (m, afterMagic) := read32 bs | .error .truncated
  if m != magic then .error .badMagic else
  let some (v, afterVersion) := read32 afterMagic | .error .truncated
  if v != frameVersion then .error .badVersion else
  let some (schemaVersion, afterSchema) := read32 afterVersion | .error .truncated
  let some (nRecords, body) := read32 afterSchema | .error .truncated
  if nRecords.toNat * 16 > body.length then .error .impossibleCount else
  let (records, tail) ← readRecords nRecords.toNat body
  if tail.isEmpty then .ok ⟨schemaVersion, records⟩ else .error .trailingBytes

/-- Executable decoder with a tail-recursive record loop. -/
def decodeTail (bs : Bytes) : Except Error Frame := do
  if bs.length > maxBytes then .error .tooLarge else
  let some (m, afterMagic) := read32 bs | .error .truncated
  if m != magic then .error .badMagic else
  let some (v, afterVersion) := read32 afterMagic | .error .truncated
  if v != frameVersion then .error .badVersion else
  let some (schemaVersion, afterSchema) := read32 afterVersion | .error .truncated
  let some (nRecords, body) := read32 afterSchema | .error .truncated
  if nRecords.toNat * 16 > body.length then .error .impossibleCount else
  let (records, tail) ← readRecordsTail nRecords.toNat body
  if tail.isEmpty then .ok ⟨schemaVersion, records⟩ else .error .trailingBytes

theorem decodeTail_eq (bs : Bytes) : decodeTail bs = decode bs := by
  unfold decodeTail decode
  simp only [readRecordsTail_eq]

/-- Executable decoder: top-level size checks measure the frame and body;
each nested count then uses a carried, proven unread length. -/
def decodeCount (bs : Bytes) : Except Error Frame := do
  if bs.length > maxBytes then .error .tooLarge else
  let some (m, afterMagic) := read32 bs | .error .truncated
  if m != magic then .error .badMagic else
  let some (v, afterVersion) := read32 afterMagic | .error .truncated
  if v != frameVersion then .error .badVersion else
  let some (schemaVersion, afterSchema) := read32 afterVersion | .error .truncated
  let some (nRecords, body) := read32 afterSchema | .error .truncated
  if nRecords.toNat * 16 > body.length then .error .impossibleCount else
  let (records, tail, _remaining) ← readRecordsCount nRecords.toNat body body.length
  if tail.isEmpty then .ok ⟨schemaVersion, records⟩ else .error .trailingBytes

private theorem finishCount_eq (schema : UInt32)
    (x : Except Error (List Record × Bytes)) :
    (show Except Error Frame from do
      let (records, tail, _remaining) ←
        x.map (fun (p : List Record × Bytes) => (p.1, p.2, p.2.length))
      if tail.isEmpty then .ok ⟨schema, records⟩ else .error .trailingBytes) =
    (show Except Error Frame from do
      let (records, tail) ← x
      if tail.isEmpty then .ok ⟨schema, records⟩ else .error .trailingBytes) := by
  cases x with
  | error e => rfl
  | ok p =>
    obtain ⟨records, tail⟩ := p
    rfl

theorem decodeCount_eq (bs : Bytes) : decodeCount bs = decode bs := by
  unfold decodeCount decode
  simp only [readRecordsCount_eq, finishCount_eq]


theorem decode_encodeBody (f : Frame) (h : encodable f = true) :
    decode (encodeBody f) = .ok f := by
  obtain ⟨hcount, hsize, hrecords⟩ := encodable_bounds f h
  have hlen : f.records.length.toUInt32.toNat = f.records.length :=
    nat_toUInt32_round _ hcount
  have hbody : ¬ (encodeBody f).length > maxBytes := by
    rw [encodeBody_length]
    omega
  have hpre : ¬ f.records.length * 16 >
      (f.records.flatMap encodeRecord).length := by
    have hh := records_min_length f.records
    omega
  unfold decode
  simp only [hbody, ite_false]
  unfold encodeBody
  simp only [List.append_assoc, read32_put32, hlen,
    readRecords_encode_admitted f.records [] (fun r hr => ⟨(hrecords r hr).1, (hrecords r hr).2.1, (hrecords r hr).2.2, encodable_payload f h r hr⟩)]
  simp only [hpre, ite_false]
  have hr : readRecords f.records.length (f.records.flatMap encodeRecord) =
      .ok (f.records, []) := by simpa using readRecords_encode_admitted f.records [] (fun r hr => ⟨(hrecords r hr).1, (hrecords r hr).2.1, (hrecords r hr).2.2, encodable_payload f h r hr⟩)
  rw [hr]
  rfl


theorem encode_size (f : Frame) (bs : Bytes) (h : encode f = .ok bs) :
    bs.length = frameSize f ∧ bs.length ≤ maxBytes := by
  unfold encode at h
  split at h
  · rename_i hvalid
    cases h
    exact ⟨encodeBody_length f, by rw [encodeBody_length]; exact (encodable_bounds f hvalid).2.1⟩
  · simp at h

theorem decode_encode (f : Frame) (bs : Bytes)
    (h : encode f = .ok bs) : decode bs = .ok f := by
  unfold encode at h
  split at h
  · rename_i hvalid
    cases h
    exact decode_encodeBody f hvalid
  · simp at h

theorem decode_exact (bs : Bytes) (f : Frame)
    (h : decode bs = .ok f) : encode f = .ok bs := by
  unfold decode at h
  split at h <;> try simp at h
  have hcap : bs.length ≤ maxBytes := by omega
  cases hm : read32 bs with
  | none => simp [hm] at h
  | some p =>
    obtain ⟨m, afterMagic⟩ := p
    simp only [hm] at h
    split at h <;> try simp at h
    have hmagic : m = magic := by
      rename_i heq
      exact heq
    cases hv : read32 afterMagic with
    | none => simp [hv] at h
    | some p =>
      obtain ⟨v, afterVersion⟩ := p
      simp only [hv] at h
      split at h <;> try simp at h
      have hversion : v = frameVersion := by
        rename_i heq
        exact heq
      cases hs : read32 afterVersion with
      | none => simp [hs] at h
      | some p =>
        obtain ⟨schema, afterSchema⟩ := p
        simp only [hs] at h
        cases hc : read32 afterSchema with
        | none => simp [hc] at h
        | some p =>
          obtain ⟨nRecords, body⟩ := p
          simp only [hc] at h
          split at h <;> try simp at h
          cases hr : readRecords nRecords.toNat body with
          | error e => simp [hr, bind, Except.bind] at h
          | ok p =>
            obtain ⟨records, tail⟩ := p
            simp only [hr, bind, Except.bind] at h
            split at h <;> try simp at h
            have htail : tail = [] := by
              rename_i hempty
              simpa using hempty
            cases h
            obtain ⟨hbody, hlen⟩ := readRecords_exact _ _ _ _ hr
            have hrecords := readRecords_bounds _ _ _ _ hr
            have hfront1 := read32_exact bs m afterMagic hm
            have hfront2 := read32_exact afterMagic v afterVersion hv
            have hfront3 := read32_exact afterVersion schema afterSchema hs
            have hfront4 := read32_exact afterSchema nRecords body hc
            have hbytes : bs = encodeBody ⟨schema, records⟩ := by
              simp [hfront1, hfront2, hfront3, hfront4, hbody,
                htail, hmagic, hversion, encodeBody, hlen,
                Nat.toUInt32, UInt32.ofNat_toNat, List.append_assoc]
            have hvalid : encodable ⟨schema, records⟩ = true := by
              simp only [encodable, Bool.and_eq_true, decide_eq_true_eq]
              refine ⟨⟨?_, ?_⟩, List.all_eq_true.mpr ?_⟩
              · rw [hlen]
                unfold u32Max
                have := UInt32.toNat_lt nRecords
                omega
              · rw [← encodeBody_length, ← hbytes]
                exact hcap
              · intro r hm
                obtain ⟨hn, ht, hss⟩ := hrecords r hm
                simp only [Bool.and_eq_true, decide_eq_true_eq]
                refine ⟨⟨⟨?_, ?_⟩, List.all_eq_true.mpr ?_⟩, ?_⟩
                · unfold u32Max; omega
                · unfold u32Max; omega
                · intro s hs
                  simp only [decide_eq_true_eq]
                  have := hss s hs
                  unfold u32Max
                  omega
                · exact readRecords_payload _ _ _ _ hr r hm
            simp [encode, hvalid, ← hbytes]

theorem decodeCount_encodeTail (f : Frame) (bs : Bytes)
    (h : encodeTail f = .ok bs) : decodeCount bs = .ok f := by
  rw [decodeCount_eq]
  exact decode_encode f bs (encodeTail_eq f ▸ h)

theorem decodeCount_exact (bs : Bytes) (f : Frame)
    (h : decodeCount bs = .ok f) : encodeTail f = .ok bs := by
  rw [encodeTail_eq]
  exact decode_exact bs f (decodeCount_eq bs ▸ h)

theorem encode_shape (f : Frame) (bs : Bytes)
    (h : encode f = .ok bs) :
    bs = put32 magic ++ put32 frameVersion ++ put32 f.schemaVersion ++
      put32 f.records.length.toUInt32 ++ f.records.flatMap encodeRecord := by
  unfold encode at h
  split at h
  · cases h
    rfl
  · simp at h

theorem decode_shape (bs : Bytes) (f : Frame)
    (h : decode bs = .ok f) :
    bs = put32 magic ++ put32 frameVersion ++ put32 f.schemaVersion ++
      put32 f.records.length.toUInt32 ++ f.records.flatMap encodeRecord :=
  encode_shape f bs (decode_exact bs f h)

theorem decode_suffix (bs : Bytes) (f : Frame)
    (h : decode bs = .ok f) :
    bs.drop 16 = f.records.flatMap encodeRecord := by
  rw [decode_shape bs f h]
  simp [put32, List.drop_append]


end Lakeport.Web.Wire.Raw
