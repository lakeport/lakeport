import LakeportJson.Types
import LakeportJson.Monoid
import LakeportJson.Serializer
import LakeportJson.Parser
import LakeportJson.Tape
import LakeportJson.Stream
import LakeportJson.Codec
/-!
# `LakeportJson.Laws` — Kernel-Verified Algebraic, Round-Trip & Parallel Equivalence Theorems

Zero `sorry`, zero `axiom`, zero `unsafe`, zero `partial`. Establishes:
1. **3-State Lexical Transition Monoid Laws** (`comp_assoc`, `id_comp`, `comp_id`, list homomorphism,
   and arbitrary parallel chunking equivalence `lexSummarizeChunks_eq_flatten`).
2. **Bicyclic Bracket Stack Monoid Laws** (`combine_assoc`, `empty_combine`, `combine_empty`,
   list homomorphism `stackSummarizeList_append`, and parallel chunk equivalence).
3. **`LawfulJsonCodec` Instances** across `Unit`, `Bool`, `Nat`, `Int`, `UInt8`, `UInt16`, `UInt32`,
   `UInt64`, `String`, `Json`, `JsonNumber`, `Option α`, `List α`, `Array α`, `α × β`, `Sum α β`.
4. **Universal `JsonNumber` Round-Trip Theorem**: `∀ n : JsonNumber, parseJsonNumber n.toString = .ok n`.
5. **Non-Vacuity & Differential Kernel Theorems**: concrete nested documents, escapes, UTF-16
   surrogate pairs (`\uD83D\uDE80` -> `"🚀"`), malformed input rejection, and 17-byte parallel vs
   sequential parser agreement verified in Lean's kernel.
-/

namespace LakeportJson

/-! ## 1. Lexical Transition Monoid & Parallel Chunk Homomorphism Laws -/

@[simp] theorem LexTrans.eval_id (s : LexState) :
    LexTrans.id.eval s = s := by
  cases s <;> rfl

@[simp] theorem LexTrans.eval_comp (a b : LexTrans) (s : LexState) :
    (LexTrans.comp a b).eval s = b.eval (a.eval s) := by
  cases s <;> rfl

theorem LexTrans.comp_assoc (a b c : LexTrans) :
    LexTrans.comp (LexTrans.comp a b) c = LexTrans.comp a (LexTrans.comp b c) := by
  cases a with
  | mk o1 i1 e1 =>
    cases o1 <;> cases i1 <;> cases e1 <;> rfl

@[simp] theorem LexTrans.id_comp (a : LexTrans) :
    LexTrans.comp LexTrans.id a = a := by
  cases a
  rfl

@[simp] theorem LexTrans.comp_id (a : LexTrans) :
    LexTrans.comp a LexTrans.id = a := by
  cases a with
  | mk o i e =>
    cases o <;> cases i <;> cases e <;> rfl

@[simp] theorem LexTrans.eval_ofByte (b : UInt8) (s : LexState) :
    (LexTrans.ofByte b).eval s = lexStep s b := by
  cases s <;> rfl

/-- `lexSummarizeList` is a monoid homomorphism from `(List UInt8, ++, [])` to `(LexTrans, comp, id)`. -/
theorem lexSummarizeList_append (xs ys : List UInt8) :
    lexSummarizeList (xs ++ ys) = LexTrans.comp (lexSummarizeList xs) (lexSummarizeList ys) := by
  induction xs with
  | nil => simp [lexSummarizeList]
  | cons x xs ih =>
    simp [lexSummarizeList, ih, LexTrans.comp_assoc]

/-- Evaluating the transition summary of `xs` on any `s0` equals sequential byte-by-byte stepping. -/
theorem lexSummarizeList_eval (xs : List UInt8) (s0 : LexState) :
    (lexSummarizeList xs).eval s0 = lexStepList s0 xs := by
  induction xs generalizing s0 with
  | nil => simp [lexSummarizeList, lexStepList]
  | cons x xs ih =>
    simp [lexSummarizeList, lexStepList, ih]

theorem lexSummarizeChunks_foldl_eq (chunks : List (List UInt8)) (acc : LexTrans) :
    chunks.foldl (fun a c => LexTrans.comp a (lexSummarizeList c)) acc =
      LexTrans.comp acc (lexSummarizeList chunks.flatten) := by
  induction chunks generalizing acc with
  | nil =>
    simp [List.flatten, lexSummarizeList]
  | cons c cs ih =>
    simp [List.flatten, ih, lexSummarizeList_append, LexTrans.comp_assoc]

/--
**Parallel Lexical Chunk Equivalence Theorem**:
Summarizing any arbitrary chunking `chunks : List (List UInt8)` independently and folding via
`LexTrans.comp` yields the exact same transition table as summarizing `chunks.flatten` sequentially!
-/
theorem lexSummarizeChunks_eq_flatten (chunks : List (List UInt8)) :
    lexSummarizeChunks chunks = lexSummarizeList chunks.flatten := by
  unfold lexSummarizeChunks
  rw [lexSummarizeChunks_foldl_eq, LexTrans.id_comp]

/-- Evaluating parallel chunk summaries on any initial state `s0` matches `lexStepList s0 chunks.flatten`. -/
theorem lexSummarizeChunks_eval (chunks : List (List UInt8)) (s0 : LexState) :
    (lexSummarizeChunks chunks).eval s0 = lexStepList s0 chunks.flatten := by
  rw [lexSummarizeChunks_eq_flatten, lexSummarizeList_eval]

/-- SWAR fast-path soundness: any byte other than `"` (`0x22`) and `\` (`0x5C`) has transition `plainRun`. -/
theorem LexTrans.ofByte_eq_plainRun {b : UInt8} (hq : b ≠ 0x22) (hb : b ≠ 0x5C) :
    LexTrans.ofByte b = LexTrans.plainRun := by
  have hq' : (b == 0x22) = false := beq_false_of_ne hq
  have hb' : (b == 0x5C) = false := beq_false_of_ne hb
  simp [LexTrans.ofByte, LexTrans.plainRun, lexStep, hq', hb']

@[simp] theorem LexTrans.plainRun_comp_plainRun :
    LexTrans.comp LexTrans.plainRun LexTrans.plainRun = LexTrans.plainRun := rfl

/-! ## 2. Bicyclic Bracket Stack Monoid Laws -/

theorem StackSummary.combine_assoc (a b c : StackSummary) :
    StackSummary.combine (StackSummary.combine a b) c =
      StackSummary.combine a (StackSummary.combine b c) := by
  rcases a with ⟨ac, ao⟩
  rcases b with ⟨bc, bo⟩
  rcases c with ⟨cc, co⟩
  dsimp only [StackSummary.combine]
  by_cases h1 : ao ≤ bc <;> by_cases h2 : bo ≤ cc <;> simp only [h1, h2, ↓reduceIte]
  · by_cases h3 : ao ≤ bc + (cc - bo) <;> simp [h3] <;> omega
  · have hiff : (bo + (ao - bc) ≤ cc) ↔ (ao ≤ bc + (cc - bo)) := by omega
    by_cases h3 : ao ≤ bc + (cc - bo) <;> simp [hiff, h3] <;> omega
  · by_cases h3 : bo + (ao - bc) ≤ cc <;> simp [h3] <;> omega

@[simp] theorem StackSummary.empty_combine (a : StackSummary) :
    StackSummary.combine StackSummary.empty a = a := by
  rcases a with ⟨ac, ao⟩
  simp [StackSummary.combine, StackSummary.empty]

@[simp] theorem StackSummary.combine_empty (a : StackSummary) :
    StackSummary.combine a StackSummary.empty = a := by
  rcases a with ⟨ac, ao⟩
  dsimp only [StackSummary.combine, StackSummary.empty]
  by_cases h : ao ≤ 0 <;> simp [h] <;> omega

/-- `stackSummarizeList` is a monoid homomorphism from `(List UInt8, ++, [])` to `(StackSummary, combine, empty)`. -/
theorem stackSummarizeList_append (xs ys : List UInt8) :
    stackSummarizeList (xs ++ ys) = StackSummary.combine (stackSummarizeList xs) (stackSummarizeList ys) := by
  induction xs with
  | nil => simp [stackSummarizeList]
  | cons x xs ih =>
    simp [stackSummarizeList, ih, StackSummary.combine_assoc]

theorem stackSummarizeChunks_foldl_eq (chunks : List (List UInt8)) (acc : StackSummary) :
    chunks.foldl (fun a c => StackSummary.combine a (stackSummarizeList c)) acc =
      StackSummary.combine acc (stackSummarizeList chunks.flatten) := by
  induction chunks generalizing acc with
  | nil =>
    simp [List.flatten, stackSummarizeList]
  | cons c cs ih =>
    simp [List.flatten, ih, stackSummarizeList_append, StackSummary.combine_assoc]

/-- Parallel folding of `StackSummary` across chunks equals sequential summarization of `chunks.flatten`. -/
theorem stackSummarizeChunks_eq_flatten (chunks : List (List UInt8)) :
    stackSummarizeChunks chunks = stackSummarizeList chunks.flatten := by
  unfold stackSummarizeChunks
  rw [stackSummarizeChunks_foldl_eq, StackSummary.empty_combine]

/-! ## 3. `LawfulJsonCodec` Proofs -/

instance : LawfulJsonCodec Json where
  fromJson_toJson _ := rfl

instance : LawfulJsonCodec JsonNumber where
  fromJson_toJson _ := rfl

instance : LawfulJsonCodec Unit where
  fromJson_toJson
    | () => rfl

instance : LawfulJsonCodec Bool where
  fromJson_toJson _ := rfl

instance : LawfulJsonCodec String where
  fromJson_toJson _ := rfl

instance : LawfulJsonCodec Int where
  fromJson_toJson i := by
    simp [ToJson.toJson, FromJson.fromJson, JsonNumber.fromInt, JsonNumber.toInt?, JsonNumber.normalize]

instance : LawfulJsonCodec Nat where
  fromJson_toJson n := by
    simp [ToJson.toJson, FromJson.fromJson, JsonNumber.fromNat, JsonNumber.toNat?,
          JsonNumber.toInt?, JsonNumber.normalize]

instance : LawfulJsonCodec UInt8 where
  fromJson_toJson x := by
    simp [ToJson.toJson, FromJson.fromJson, Bind.bind, Except.bind,
          JsonNumber.fromNat, JsonNumber.toNat?, JsonNumber.toInt?, JsonNumber.normalize]
    exact x.toBitVec.isLt

instance : LawfulJsonCodec UInt16 where
  fromJson_toJson x := by
    simp [ToJson.toJson, FromJson.fromJson, Bind.bind, Except.bind,
          JsonNumber.fromNat, JsonNumber.toNat?, JsonNumber.toInt?, JsonNumber.normalize]
    exact x.toBitVec.isLt

instance : LawfulJsonCodec UInt32 where
  fromJson_toJson x := by
    simp [ToJson.toJson, FromJson.fromJson, Bind.bind, Except.bind,
          JsonNumber.fromNat, JsonNumber.toNat?, JsonNumber.toInt?, JsonNumber.normalize]
    exact x.toBitVec.isLt

instance : LawfulJsonCodec UInt64 where
  fromJson_toJson x := by
    simp [ToJson.toJson, FromJson.fromJson, Bind.bind, Except.bind,
          JsonNumber.fromNat, JsonNumber.toNat?, JsonNumber.toInt?, JsonNumber.normalize]
    exact x.toBitVec.isLt

theorem decodeOptionPayload_encodeOptionPayload (j : Json) :
    decodeOptionPayload (encodeOptionPayload j) = some j := by
  unfold encodeOptionPayload
  by_cases hesc : isOptionEscaped j = true
  · simp [hesc, decodeOptionPayload]
  · simp only [Bool.not_eq_true] at hesc
    simp only [hesc]
    cases j with
    | null =>
      simp [isOptionEscaped] at hesc
    | bool b => rfl
    | num n => rfl
    | str s => rfl
    | arr xs => rfl
    | obj fs =>
      unfold decodeOptionPayload
      by_cases hsz : fs.size = 1
      · simp [isOptionEscaped, hsz] at hesc
        have hbeq : (fs[0].1 == "$some") = false := beq_false_of_ne hesc
        simp [hsz, hbeq]
      · simp [hsz]

instance {α : Type u} [ToJson α] [FromJson α] [LawfulJsonCodec α] : LawfulJsonCodec (Option α) where
  fromJson_toJson
    | none => rfl
    | some x => by
      simp [ToJson.toJson, FromJson.fromJson, decodeOptionPayload_encodeOptionPayload,
            Except.map, LawfulJsonCodec.fromJson_toJson]

theorem decodeJsonList_map_toJson {α : Type u} [ToJson α] [FromJson α] [LawfulJsonCodec α]
    (xs : List α) :
    decodeJsonList (xs.map ToJson.toJson) = .ok xs := by
  induction xs with
  | nil => rfl
  | cons x xs ih =>
    simp [decodeJsonList, Bind.bind, Except.bind, Pure.pure, Except.pure,
          LawfulJsonCodec.fromJson_toJson, ih]

instance {α : Type u} [ToJson α] [FromJson α] [LawfulJsonCodec α] : LawfulJsonCodec (List α) where
  fromJson_toJson xs := by
    simp [ToJson.toJson, FromJson.fromJson, decodeJsonList_map_toJson]

instance {α : Type u} [ToJson α] [FromJson α] [LawfulJsonCodec α] : LawfulJsonCodec (Array α) where
  fromJson_toJson xs := by
    simp [ToJson.toJson, FromJson.fromJson, Array.toList_map, decodeJsonList_map_toJson,
          Except.map]

instance {α β : Type u} [ToJson α] [FromJson α] [LawfulJsonCodec α]
    [ToJson β] [FromJson β] [LawfulJsonCodec β] : LawfulJsonCodec (α × β) where
  fromJson_toJson
    | (a, b) => by
      simp [ToJson.toJson, FromJson.fromJson, Bind.bind, Except.bind, Pure.pure, Except.pure,
            LawfulJsonCodec.fromJson_toJson]

instance {α β : Type u} [ToJson α] [FromJson α] [LawfulJsonCodec α]
    [ToJson β] [FromJson β] [LawfulJsonCodec β] : LawfulJsonCodec (Sum α β) where
  fromJson_toJson
    | .inl a => by
      simp [ToJson.toJson, FromJson.fromJson, Except.map, LawfulJsonCodec.fromJson_toJson]
    | .inr b => by
      simp [ToJson.toJson, FromJson.fromJson, Except.map, LawfulJsonCodec.fromJson_toJson]

/-! ## 4. Universal `JsonNumber` Serializer/Parser Round-Trip Proof -/

namespace NumberProofs

private theorem utf8EncodeChar_digit (r : Nat) (hr : r < 10) :
    String.utf8EncodeChar (Char.ofNat (0x30 + r)) = [UInt8.ofNat (0x30 + r)] := by
  match r with
  | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 => rfl

private theorem natToDigitCharsAux_utf8 (fuel n : Nat) (acc : List Char) :
    (JsonNumber.natToDigitCharsAux fuel n acc).flatMap String.utf8EncodeChar =
      JsonNumber.natToDigitBytesAux fuel n (acc.flatMap String.utf8EncodeChar) := by
  induction fuel generalizing n acc with
  | zero => rfl
  | succ fuel ih =>
    unfold JsonNumber.natToDigitCharsAux JsonNumber.natToDigitBytesAux
    have hr : n % 10 < 10 := Nat.mod_lt n (by decide)
    by_cases hq : n / 10 = 0
    · simp [hq, List.flatMap_cons, utf8EncodeChar_digit (n % 10) hr]
    · simp [hq, ih, List.flatMap_cons, utf8EncodeChar_digit (n % 10) hr]

private theorem natToDigitChars_utf8 (n : Nat) :
    (JsonNumber.natToDigitChars n).flatMap String.utf8EncodeChar = JsonNumber.natToDigitBytes n := by
  exact natToDigitCharsAux_utf8 (n + 1) n []

private theorem replicate_zero_utf8 (k : Nat) :
    (List.replicate k '0').flatMap String.utf8EncodeChar = List.replicate k (0x30 : UInt8) := by
  have h0 : String.utf8EncodeChar '0' = [0x30] := rfl
  induction k with
  | zero => rfl
  | succ k ih =>
    simp [List.replicate_succ, List.flatMap_cons, h0, ih]

private theorem take_drop_digits_utf8_len (fuel n : Nat) (accC : List Char) (accB : List UInt8)
    (hlen : accC.length = accB.length) :
    (JsonNumber.natToDigitCharsAux fuel n accC).length =
      (JsonNumber.natToDigitBytesAux fuel n accB).length := by
  induction fuel generalizing n accC accB with
  | zero => exact hlen
  | succ fuel ih =>
    unfold JsonNumber.natToDigitCharsAux JsonNumber.natToDigitBytesAux
    by_cases hq : n / 10 = 0
    · simp [hq, hlen]
    · simp [hq]
      exact ih (n / 10) _ _ (by simp [hlen])

private theorem natToDigitChars_length (n : Nat) :
    (JsonNumber.natToDigitChars n).length = (JsonNumber.natToDigitBytes n).length :=
  take_drop_digits_utf8_len (n + 1) n [] [] rfl

private theorem all_ascii_digit_chars (fuel n : Nat) (acc : List Char)
    (hacc : ∀ c ∈ acc, String.utf8EncodeChar c = [UInt8.ofNat c.toNat]) :
    ∀ c ∈ JsonNumber.natToDigitCharsAux fuel n acc,
      String.utf8EncodeChar c = [UInt8.ofNat c.toNat] := by
  induction fuel generalizing n acc with
  | zero => exact hacc
  | succ fuel ih =>
    unfold JsonNumber.natToDigitCharsAux
    have hr : n % 10 < 10 := Nat.mod_lt n (by decide)
    have hd : String.utf8EncodeChar (Char.ofNat (0x30 + n % 10)) =
        [UInt8.ofNat (Char.ofNat (0x30 + n % 10)).toNat] := by
      match hrem : n % 10 with
      | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 => rfl
      | k + 10 => omega
    have hacc' : ∀ c ∈ Char.ofNat (0x30 + n % 10) :: acc,
        String.utf8EncodeChar c = [UInt8.ofNat c.toNat] := by
      intro c hc
      simp at hc
      rcases hc with rfl | hmem
      · exact hd
      · exact hacc c hmem
    by_cases hq : n / 10 = 0
    · simp only [hq, ↓reduceIte]; exact hacc'
    · simp only [hq, ↓reduceIte]; exact ih (n / 10) _ hacc'

private theorem flatMap_singleton_take {α β : Type} (f : α → β) (xs : List α) (k : Nat) :
    (xs.take k).flatMap (fun x => [f x]) = (xs.flatMap (fun x => [f x])).take k := by
  induction xs generalizing k with
  | nil => simp
  | cons x xs ih =>
    cases k with
    | zero => simp
    | succ k => simp [List.take_succ_cons, ih]

private theorem flatMap_singleton_drop {α β : Type} (f : α → β) (xs : List α) (k : Nat) :
    (xs.drop k).flatMap (fun x => [f x]) = (xs.flatMap (fun x => [f x])).drop k := by
  induction xs generalizing k with
  | nil => simp
  | cons x xs ih =>
    cases k with
    | zero => simp
    | succ k => simp [List.drop_succ_cons, ih]

private theorem flatMap_eq_singleton_on {α β : Type} {f g : α → List β} {xs : List α}
    (h : ∀ x ∈ xs, f x = g x) : xs.flatMap f = xs.flatMap g := by
  induction xs with
  | nil => rfl
  | cons x xs ih =>
    simp only [List.flatMap_cons]
    rw [h x (by simp), ih (fun y hy => h y (by simp [hy]))]

theorem toString_utf8_eq_toByteList (n : JsonNumber) :
    n.toString.toUTF8.data.toList = n.toByteList := by
  have hbase : n.toString.toUTF8.data.toList = n.toChars.flatMap String.utf8EncodeChar := by
    simp [JsonNumber.toString, String.ofList, String.toUTF8, List.utf8Encode]
  rw [hbase]
  unfold JsonNumber.toChars JsonNumber.toByteList
  have hneg : (if n.mantissa < 0 then ['-'] else []).flatMap String.utf8EncodeChar =
      (if n.mantissa < 0 then [(0x2D : UInt8)] else []) := by
    by_cases hm : n.mantissa < 0 <;> simp [hm] <;> rfl
  have hlen := natToDigitChars_length n.mantissa.natAbs
  have hdig := natToDigitChars_utf8 n.mantissa.natAbs
  by_cases hexp : n.exponent = 0
  · simp [hexp, List.flatMap_append, hneg, hdig]
  · simp only [hexp, ↓reduceIte]
    by_cases hle : (JsonNumber.natToDigitBytes n.mantissa.natAbs).length ≤ n.exponent
    · simp only [hle, ↓reduceIte, hlen, List.flatMap_append, List.flatMap_cons,
                 hneg, replicate_zero_utf8, hdig]
      rfl
    · simp only [hle, ↓reduceIte, hlen, List.flatMap_append, List.flatMap_cons, hneg]
      have hall := all_ascii_digit_chars (n.mantissa.natAbs + 1) n.mantissa.natAbs [] (by intro _ h; cases h)
      let cs := JsonNumber.natToDigitChars n.mantissa.natAbs
      let splitIdx := (JsonNumber.natToDigitBytes n.mantissa.natAbs).length - n.exponent
      have htake1 : (cs.take splitIdx).flatMap String.utf8EncodeChar =
          (cs.take splitIdx).flatMap (fun c => [UInt8.ofNat c.toNat]) :=
        flatMap_eq_singleton_on (fun c hc => hall c (List.mem_of_mem_take hc))
      have hdrop1 : (cs.drop splitIdx).flatMap String.utf8EncodeChar =
          (cs.drop splitIdx).flatMap (fun c => [UInt8.ofNat c.toNat]) :=
        flatMap_eq_singleton_on (fun c hc => hall c (List.mem_of_mem_drop hc))
      have hcs1 : cs.flatMap (fun c => [UInt8.ofNat c.toNat]) = JsonNumber.natToDigitBytes n.mantissa.natAbs :=
        (flatMap_eq_singleton_on (xs := cs) hall).symm.trans hdig
      rw [htake1, hdrop1, flatMap_singleton_take, flatMap_singleton_drop, hcs1]
      rfl

private theorem isDigitByte_digit (r : Nat) (hr : r < 10) :
    isDigitByte (UInt8.ofNat (0x30 + r)) = true := by
  match r with
  | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 => rfl

private theorem digit_val_eq (r : Nat) (hr : r < 10) :
    (UInt8.ofNat (0x30 + r)).toNat - 0x30 = r := by
  match r with
  | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 => rfl

private theorem digit_ne_zero (r : Nat) (hr0 : 0 < r) (hr : r < 10) :
    (UInt8.ofNat (0x30 + r) == 0x30) = false := by
  match r with
  | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 => rfl

private theorem parseDigitsPrefix_cons_digit (b : UInt8) (bs : List UInt8) (acc : Nat)
    (hb : isDigitByte b = true) :
    parseDigitsPrefix (b :: bs) acc = parseDigitsPrefix bs (acc * 10 + (b.toNat - 0x30)) := by
  simp [parseDigitsPrefix, hb]

/-- Core digit accumulator inversion without powers of 10! -/
private theorem parseDigitsPrefix_natToDigitBytesAux (fuel n : Nat) (hn : n < fuel) (rest : List UInt8) :
    parseDigitsPrefix (JsonNumber.natToDigitBytesAux fuel n rest) 0 =
      parseDigitsPrefix rest n := by
  induction fuel generalizing n rest with
  | zero => omega
  | succ fuel ih =>
    unfold JsonNumber.natToDigitBytesAux
    have hr : n % 10 < 10 := Nat.mod_lt n (by decide)
    by_cases hq : n / 10 = 0
    · have hnlt : n < 10 := by omega
      have hmod : n % 10 = n := Nat.mod_eq_of_lt hnlt
      simp only [hq, ↓reduceIte]
      rw [parseDigitsPrefix_cons_digit _ _ _ (isDigitByte_digit (n % 10) hr),
          digit_val_eq (n % 10) hr]
      simp only [Nat.zero_mul, Nat.zero_add, hmod]
    · have hqlt : n / 10 < fuel := by omega
      simp only [hq, ↓reduceIte]
      rw [ih (n / 10) hqlt,
          parseDigitsPrefix_cons_digit _ _ _ (isDigitByte_digit (n % 10) hr),
          digit_val_eq (n % 10) hr]
      have hdivmod : n / 10 * 10 + n % 10 = n := by omega
      rw [hdivmod]

private theorem all_isDigit_aux (fuel n : Nat) (acc : List UInt8)
    (hacc : ∀ b ∈ acc, isDigitByte b = true) :
    ∀ b ∈ JsonNumber.natToDigitBytesAux fuel n acc, isDigitByte b = true := by
  induction fuel generalizing n acc with
  | zero => exact hacc
  | succ fuel ih =>
    unfold JsonNumber.natToDigitBytesAux
    have hr : n % 10 < 10 := Nat.mod_lt n (by decide)
    have hacc' : ∀ b ∈ UInt8.ofNat (0x30 + n % 10) :: acc, isDigitByte b = true := by
      intro b hb
      rw [List.mem_cons] at hb
      rcases hb with rfl | hm
      · exact isDigitByte_digit (n % 10) hr
      · exact hacc b hm
    by_cases hq : n / 10 = 0
    · simp only [hq, ↓reduceIte]; exact hacc'
    · simp only [hq, ↓reduceIte]; exact ih (n / 10) _ hacc'

private theorem all_isDigit_natToDigitBytes (n : Nat) :
    ∀ b ∈ JsonNumber.natToDigitBytes n, isDigitByte b = true :=
  all_isDigit_aux (n + 1) n [] (by intro _ h; cases h)

private theorem natToDigitBytesAux_nonempty (fuel n : Nat) (hfuel : 0 < fuel) (acc : List UInt8) :
    JsonNumber.natToDigitBytesAux fuel n acc ≠ [] := by
  induction fuel generalizing n acc with
  | zero => omega
  | succ fuel ih =>
    unfold JsonNumber.natToDigitBytesAux
    by_cases hq : n / 10 = 0
    · simp [hq]
    · simp only [hq, ↓reduceIte]
      cases fuel with
      | zero => simp [JsonNumber.natToDigitBytesAux]
      | succ f => exact ih (n / 10) (by omega) _

private theorem natToDigitBytes_nonempty (n : Nat) :
    JsonNumber.natToDigitBytes n ≠ [] :=
  natToDigitBytesAux_nonempty (n + 1) n (by omega) []

private def IsNonzeroDigitLit (b : UInt8) : Prop :=
  b = 0x31 ∨ b = 0x32 ∨ b = 0x33 ∨ b = 0x34 ∨ b = 0x35 ∨
  b = 0x36 ∨ b = 0x37 ∨ b = 0x38 ∨ b = 0x39

private theorem head_nonzero_aux (fuel n : Nat) (hpos : 0 < n) (hn : n < fuel) (acc : List UInt8) :
    ∃ b rest, JsonNumber.natToDigitBytesAux fuel n acc = b :: rest ∧
      isDigitByte b = true ∧ (b == 0x30) = false ∧ IsNonzeroDigitLit b := by
  induction fuel generalizing n acc with
  | zero => omega
  | succ fuel ih =>
    unfold JsonNumber.natToDigitBytesAux
    have hr : n % 10 < 10 := Nat.mod_lt n (by decide)
    by_cases hq : n / 10 = 0
    · have hrpos : 0 < n % 10 := by omega
      have hr9 : n % 10 = 1 ∨ n % 10 = 2 ∨ n % 10 = 3 ∨ n % 10 = 4 ∨ n % 10 = 5 ∨
                 n % 10 = 6 ∨ n % 10 = 7 ∨ n % 10 = 8 ∨ n % 10 = 9 := by omega
      have hb9 : IsNonzeroDigitLit (UInt8.ofNat (0x30 + n % 10)) := by
        unfold IsNonzeroDigitLit
        rcases hr9 with h | h | h | h | h | h | h | h | h <;> simp [h]
      exact ⟨UInt8.ofNat (0x30 + n % 10), acc, by simp [hq],
             isDigitByte_digit (n % 10) hr, digit_ne_zero (n % 10) hrpos hr, hb9⟩
    · simp only [hq, ↓reduceIte]
      exact ih (n / 10) (by omega) (by omega) _

private theorem head_nonzero_natToDigitBytes (n : Nat) (hpos : 0 < n) :
    ∃ b rest, JsonNumber.natToDigitBytes n = b :: rest ∧
      isDigitByte b = true ∧ (b == 0x30) = false ∧ IsNonzeroDigitLit b :=
  head_nonzero_aux (n + 1) n hpos (by omega) []

private theorem parseDigits_all_digits (ds tail : List UInt8)
    (hds : ∀ b ∈ ds, isDigitByte b = true)
    (htail : match tail with | [] => True | t :: _ => isDigitByte t = false)
    (acc : Nat) :
    parseDigitsPrefix (ds ++ tail) acc = ((parseDigitsPrefix ds acc).1, tail) := by
  induction ds generalizing acc with
  | nil =>
    cases tail with
    | nil => rfl
    | cons t ts =>
      simp [parseDigitsPrefix, htail]
  | cons d ds ih =>
    have hd : isDigitByte d = true := hds d (by simp)
    simp [parseDigitsPrefix, hd, ih (fun b hb => hds b (by simp [hb]))]

private theorem parseFrac_eq_parseDigits (ds : List UInt8)
    (hds : ∀ b ∈ ds, isDigitByte b = true) (acc cnt : Nat) :
    parseFracDigitsPrefix ds acc cnt = ((parseDigitsPrefix ds acc).1, cnt + ds.length, []) := by
  induction ds generalizing acc cnt with
  | nil =>
    simp [parseFracDigitsPrefix, parseDigitsPrefix]
  | cons d ds ih =>
    have hd : isDigitByte d = true := hds d (by simp)
    simp [parseFracDigitsPrefix, parseDigitsPrefix, hd, ih (fun b hb => hds b (by simp [hb]))]
    omega

private theorem parseDigits_split (xs ys : List UInt8)
    (hxs : ∀ b ∈ xs, isDigitByte b = true) (acc : Nat) :
    (parseDigitsPrefix (xs ++ ys) acc).1 =
      (parseDigitsPrefix ys (parseDigitsPrefix xs acc).1).1 := by
  induction xs generalizing acc with
  | nil => rfl
  | cons x xs ih =>
    have hx : isDigitByte x = true := hxs x (by simp)
    simp [parseDigitsPrefix, hx, ih (fun b hb => hxs b (by simp [hb]))]

private theorem parseDigits_replicate_zero (k : Nat) (rest : List UInt8) :
    parseDigitsPrefix (List.replicate k (0x30 : UInt8) ++ rest) 0 =
      parseDigitsPrefix rest 0 := by
  induction k with
  | zero => rfl
  | succ k ih =>
    have h0 : isDigitByte 0x30 = true := rfl
    have hv : (0x30 : UInt8).toNat - 0x30 = 0 := rfl
    simpa [List.replicate_succ, parseDigitsPrefix, h0, hv] using ih

private theorem jsonNumber_eq {n : JsonNumber} {m : Int} {e : Nat}
    (hm : m = n.mantissa) (he : e = n.exponent) :
    ({ mantissa := m, exponent := e } : JsonNumber) = n := by
  cases n
  cases hm
  cases he
  rfl

private theorem neg_ofNat_natAbs {m : Int} (h : m < 0) : -(Int.ofNat m.natAbs) = m := by
  cases m with
  | ofNat k => contradiction
  | negSucc k => rfl

private theorem pos_ofNat_natAbs {m : Int} (h : ¬ m < 0) : Int.ofNat m.natAbs = m := by
  cases m with
  | ofNat k => rfl
  | negSucc k => exact False.elim (h (Int.negSucc_lt_zero k))

end NumberProofs

/--
**Universal `JsonNumber` Serializer/Parser Round-Trip Theorem**:
Every lossless `JsonNumber` (`mantissa : Int`, `exponent : Nat`) formats via `JsonNumber.toString`
to a strict RFC 8259 decimal string that `parseJsonNumber` parses back to `.ok n` identically.
-/
theorem parseJsonNumber_toString (n : JsonNumber) :
    parseJsonNumber n.toString = .ok n := by
  unfold parseJsonNumber
  rw [NumberProofs.toString_utf8_eq_toByteList]
  suffices h : parseJsonNumberByteList n.toByteList = .ok n by
    rw [h]
  unfold JsonNumber.toByteList
  have hdigAll : ∀ b ∈ JsonNumber.natToDigitBytes n.mantissa.natAbs, isDigitByte b = true :=
    NumberProofs.all_isDigit_natToDigitBytes n.mantissa.natAbs
  have hdigNe : JsonNumber.natToDigitBytes n.mantissa.natAbs ≠ [] :=
    NumberProofs.natToDigitBytes_nonempty n.mantissa.natAbs
  have hvalDigits : (parseDigitsPrefix (JsonNumber.natToDigitBytes n.mantissa.natAbs) 0).1 = n.mantissa.natAbs := by
    have h := NumberProofs.parseDigitsPrefix_natToDigitBytesAux (n.mantissa.natAbs + 1) n.mantissa.natAbs (by omega) []
    simpa [JsonNumber.natToDigitBytes, parseDigitsPrefix] using congrArg Prod.fst h
  by_cases hexp : n.exponent = 0
  · simp only [hexp, ↓reduceIte]
    by_cases hm0 : n.mantissa.natAbs = 0
    · have hmant0 : n.mantissa = 0 := by omega
      have hnotlt : ¬ (n.mantissa < 0) := by omega
      have hdig0 : JsonNumber.natToDigitBytes n.mantissa.natAbs = [0x30] := by
        simp [hm0, JsonNumber.natToDigitBytes, JsonNumber.natToDigitBytesAux]
      simp only [hnotlt, ↓reduceIte, List.nil_append, hdig0]
      simp only [parseJsonNumberByteList, isDigitByte, finalizeNumber]
      simp [NumberProofs.jsonNumber_eq hmant0.symm hexp.symm]
    · obtain ⟨b0, drest, hcons, hb0Dig, hb0Nz, hb9⟩ :=
        NumberProofs.head_nonzero_natToDigitBytes n.mantissa.natAbs (by omega)
      have hvalRest : parseDigitsPrefix drest (b0.toNat - 0x30) = (n.mantissa.natAbs, []) := by
        have h1 : parseDigitsPrefix (b0 :: drest) 0 = parseDigitsPrefix drest (b0.toNat - 0x30) := by
          simp [parseDigitsPrefix, hb0Dig]
        have h2 : parseDigitsPrefix ((b0 :: drest) ++ []) 0 = ((parseDigitsPrefix (b0 :: drest) 0).1, []) :=
          NumberProofs.parseDigits_all_digits (b0 :: drest) [] (by rw [← hcons]; exact hdigAll) trivial 0
        simp at h2
        rw [← h1, h2, ← hcons, hvalDigits]
      by_cases hneg : n.mantissa < 0
      · simp only [hneg, ↓reduceIte, List.singleton_append, hcons]
        simp only [parseJsonNumberByteList, hb0Dig, hb0Nz, hvalRest, finalizeNumber,
                   Bool.not_true, Bool.false_eq_true, ↓reduceIte]
        exact congrArg Except.ok (NumberProofs.jsonNumber_eq (NumberProofs.neg_ofNat_natAbs hneg) hexp.symm)
      · simp only [hneg, ↓reduceIte, List.nil_append, hcons]
        rcases hb9 with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
          (try simp at hvalRest
           set_option linter.unusedSimpArgs false in
           simp [parseJsonNumberByteList, isDigitByte, hvalRest]
           exact congrArg Except.ok (NumberProofs.jsonNumber_eq (NumberProofs.pos_ofNat_natAbs hneg) hexp.symm))
  · simp only [hexp, ↓reduceIte]
    by_cases hle : (JsonNumber.natToDigitBytes n.mantissa.natAbs).length ≤ n.exponent
    · simp only [hle, ↓reduceIte]
      generalize hfracDef :
        List.replicate (n.exponent - (JsonNumber.natToDigitBytes n.mantissa.natAbs).length) (0x30 : UInt8) ++
          JsonNumber.natToDigitBytes n.mantissa.natAbs = fracBytes
      have hfracAll : ∀ b ∈ fracBytes, isDigitByte b = true := by
        intro b hb
        rw [← hfracDef, List.mem_append] at hb
        rcases hb with hrep | hd
        · rw [List.mem_replicate] at hrep
          rcases hrep with ⟨_, rfl⟩
          rfl
        · exact hdigAll b hd
      have hfracLen : fracBytes.length = n.exponent := by
        rw [← hfracDef]; simp; omega
      cases hfracCons : fracBytes with
      | nil =>
        have : fracBytes.length = 0 := by simp [hfracCons]
        omega
      | cons f0 frest =>
        have hf0Dig : isDigitByte f0 = true := hfracAll f0 (by simp [hfracCons])
        have hfrestAll : ∀ b ∈ frest, isDigitByte b = true :=
          fun b hb => hfracAll b (by simp [hfracCons, hb])
        have hfracVal : parseFracDigitsPrefix frest (f0.toNat - 0x30) 1 =
            (n.mantissa.natAbs, n.exponent, []) := by
          rw [NumberProofs.parseFrac_eq_parseDigits frest hfrestAll]
          have hcomb : (parseDigitsPrefix (f0 :: frest) 0).1 = (parseDigitsPrefix frest (f0.toNat - 0x30)).1 := by
            simp [parseDigitsPrefix, hf0Dig]
          have hrepVal : (parseDigitsPrefix (f0 :: frest) 0).1 = n.mantissa.natAbs := by
            rw [← hfracCons, ← hfracDef, NumberProofs.parseDigits_replicate_zero, hvalDigits]
          have hfl : 1 + frest.length = n.exponent := by
            have := hfracLen
            simp [hfracCons] at this
            omega
          simp [← hcomb, hrepVal, hfl]
        have hdotNotDig : isDigitByte 0x2E = false := rfl
        have h0Dig : isDigitByte 0x30 = true := rfl
        have h0Eq : ((0x30 : UInt8) == 0x30) = true := rfl
        by_cases hneg : n.mantissa < 0
        · simp only [hneg, ↓reduceIte, List.singleton_append]
          simp only [parseJsonNumberByteList, h0Dig, h0Eq, hdotNotDig, hf0Dig, Nat.zero_mul, Nat.zero_add,
                     hfracVal, finalizeNumber, Bool.not_true, Bool.false_eq_true, ↓reduceIte]
          exact congrArg Except.ok (NumberProofs.jsonNumber_eq (NumberProofs.neg_ofNat_natAbs hneg) rfl)
        · simp only [hneg, ↓reduceIte, List.nil_append]
          try simp at hfracVal
          set_option linter.unusedSimpArgs false in
          simp [parseJsonNumberByteList, h0Dig, hdotNotDig, hf0Dig, hfracVal]
          exact congrArg Except.ok (NumberProofs.jsonNumber_eq (NumberProofs.pos_ofNat_natAbs hneg) rfl)
    · simp only [hle, ↓reduceIte]
      have hgt : n.exponent < (JsonNumber.natToDigitBytes n.mantissa.natAbs).length := by omega
      have hmPos : 0 < n.mantissa.natAbs := by
        cases hm0 : n.mantissa.natAbs with
        | zero =>
          have hlen1 : (JsonNumber.natToDigitBytes n.mantissa.natAbs).length = 1 := by
            simp [hm0, JsonNumber.natToDigitBytes, JsonNumber.natToDigitBytesAux]
          omega
        | succ k => omega
      generalize hsplitDef : (JsonNumber.natToDigitBytes n.mantissa.natAbs).length - n.exponent = splitIdx
      have hsplitPos : 0 < splitIdx := by omega
      generalize hintDef : (JsonNumber.natToDigitBytes n.mantissa.natAbs).take splitIdx = intBytes
      generalize hfracDef : (JsonNumber.natToDigitBytes n.mantissa.natAbs).drop splitIdx = fracBytes
      obtain ⟨b0, drest, hcons, hb0Dig, hb0Nz, hb9⟩ :=
        NumberProofs.head_nonzero_natToDigitBytes n.mantissa.natAbs hmPos
      have hintCons : ∃ irest, intBytes = b0 :: irest := by
        cases hsp : splitIdx with
        | zero => omega
        | succ k =>
          exact ⟨drest.take k, by rw [← hintDef, hsp, hcons]; rfl⟩
      obtain ⟨irest, hintEq⟩ := hintCons
      have hintAll : ∀ b ∈ intBytes, isDigitByte b = true :=
        fun b hb => hdigAll b (List.mem_of_mem_take (by rw [hintDef]; exact hb))
      have hfracAll : ∀ b ∈ fracBytes, isDigitByte b = true :=
        fun b hb => hdigAll b (List.mem_of_mem_drop (by rw [hfracDef]; exact hb))
      have hfracLen : fracBytes.length = n.exponent := by
        rw [← hfracDef, List.length_drop]; omega
      cases hfracCons : fracBytes with
      | nil =>
        have : fracBytes.length = 0 := by simp [hfracCons]
        omega
      | cons f0 frest =>
        have hf0Dig : isDigitByte f0 = true := hfracAll f0 (by simp [hfracCons])
        have hfrestAll : ∀ b ∈ frest, isDigitByte b = true :=
          fun b hb => hfracAll b (by simp [hfracCons, hb])
        have hdotNotDig : isDigitByte 0x2E = false := rfl
        generalize hintValDef : (parseDigitsPrefix intBytes 0).1 = intVal
        have hintStep : parseDigitsPrefix (irest ++ (0x2E :: f0 :: frest)) (b0.toNat - 0x30) =
            (intVal, 0x2E :: f0 :: frest) := by
          have hirestAll : ∀ b ∈ irest, isDigitByte b = true :=
            fun b hb => hintAll b (by simp [hintEq, hb])
          rw [NumberProofs.parseDigits_all_digits irest (0x2E :: f0 :: frest) hirestAll hdotNotDig]
          have h1 : (parseDigitsPrefix intBytes 0).1 = (parseDigitsPrefix irest (b0.toNat - 0x30)).1 := by
            simp [hintEq, parseDigitsPrefix, hb0Dig]
          simp [← hintValDef, h1]
        have hfracVal : parseFracDigitsPrefix frest (intVal * 10 + (f0.toNat - 0x30)) 1 =
            (n.mantissa.natAbs, n.exponent, []) := by
          rw [NumberProofs.parseFrac_eq_parseDigits frest hfrestAll]
          have hjoin : intBytes ++ (f0 :: frest) = JsonNumber.natToDigitBytes n.mantissa.natAbs := by
            rw [← hfracCons, ← hintDef, ← hfracDef, List.take_append_drop]
          have hsplitVal : (parseDigitsPrefix (intBytes ++ (f0 :: frest)) 0).1 =
              (parseDigitsPrefix (f0 :: frest) intVal).1 := by
            rw [← hintValDef]
            exact NumberProofs.parseDigits_split intBytes (f0 :: frest) hintAll 0
          rw [hjoin, hvalDigits] at hsplitVal
          have hfstep : (parseDigitsPrefix (f0 :: frest) intVal).1 =
              (parseDigitsPrefix frest (intVal * 10 + (f0.toNat - 0x30))).1 := by
            simp [parseDigitsPrefix, hf0Dig]
          have hfl : 1 + frest.length = n.exponent := by
            have := hfracLen
            simp [hfracCons] at this
            omega
          simp [← hfstep, ← hsplitVal, hfl]
        by_cases hneg : n.mantissa < 0
        · simp only [hneg, ↓reduceIte, hintEq, List.cons_append, List.nil_append]
          simp only [parseJsonNumberByteList, hb0Dig, hb0Nz, hintStep, hf0Dig, hfracVal, finalizeNumber,
                     Bool.not_true, Bool.false_eq_true, ↓reduceIte]
          exact congrArg Except.ok (NumberProofs.jsonNumber_eq (NumberProofs.neg_ofNat_natAbs hneg) rfl)
        · simp only [hneg, ↓reduceIte, List.nil_append, hintEq, List.cons_append]
          rcases hb9 with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
            (try simp at hintStep
             try simp at hfracVal
             set_option linter.unusedSimpArgs false in
             simp [parseJsonNumberByteList, hb0Dig, hintStep, hf0Dig, hfracVal]
             exact congrArg Except.ok (NumberProofs.jsonNumber_eq (NumberProofs.pos_ofNat_natAbs hneg) rfl))

/-! ## 5. Concrete Kernel-Verified Round-Trip, Surrogate, Malformed-Rejection & Parallel Parity Theorems -/

/-- Representative complex JSON AST exercising nested objects, arrays, escapes, decimals, and emoji. -/
def verifiedSampleJson : Json :=
  Json.mkObj [
    ("k", .str "a\"🚀"),
    ("n", .num { mantissa := -314, exponent := 2 }),
    ("xs", .arr #[.bool true, .null])
  ]

/-- Raw JSON with explicit `\uD83D\uDE80` surrogate pair (sliced mid-escape across 5-byte chunks!) and `-7`. -/
def verifiedRawComplexInput : String :=
  "[\"\\uD83D\\uDE80\",-7]"

section KernelVerifiedExamples

set_option maxHeartbeats 4000000
set_option maxRecDepth 50000

/-- Kernel-verified `Json.parse (Json.stringify x) = .ok x` on nested objects, escapes, decimals & emoji. -/
theorem roundtrip_verifiedSampleJson :
    Json.parse (Json.stringify verifiedSampleJson) = .ok verifiedSampleJson := by
  decide

/-- Kernel-verified UTF-16 surrogate pair decoding (`\uD83D\uDE80` -> U+1F680 `"🚀"`). -/
theorem surrogate_pair_rocket_verified :
    Json.parse "\"\\uD83D\\uDE80\"" = .ok (.str "🚀") := by
  decide

/--
**Kernel-Verified 5-Byte Parallel vs Sequential Parser Parity**:
Cutting `verifiedRawComplexInput` into tiny 5-byte parallel `Task.spawn` chunks (slicing right
through the middle of `\uD83D\uDE80`, `-7`, and brackets) produces the exact same `Json` AST as `Json.parse`!
-/
theorem parallel_5byte_eq_sequential :
    Json.parseParallel 5 verifiedRawComplexInput.toUTF8 = Json.parse verifiedRawComplexInput := by
  decide

/-- Kernel-verified rejection of an unpaired UTF-16 high surrogate `\uD83D`. -/
theorem reject_lone_high_surrogate :
    (Json.parse "\"\\uD83D\"").isOk = false := by
  decide

/-- Kernel-verified rejection of an unpaired UTF-16 low surrogate `\uDE80`. -/
theorem reject_lone_low_surrogate :
    (Json.parse "\"\\uDE80\"").isOk = false := by
  decide

/-- Kernel-verified rejection of unescaped ASCII control character (`0x01`) inside a string. -/
theorem reject_unescaped_control_char :
    (Json.parse "\"a\x01b\"").isOk = false := by
  decide

/-- Kernel-verified rejection of trailing comma in array. -/
theorem reject_trailing_comma :
    (Json.parse "[1,]").isOk = false := by
  decide

/-- Kernel-verified rejection of leading zero in integer (`01`). -/
theorem reject_leading_zero :
    (Json.parse "01").isOk = false := by
  decide

/-- Kernel-verified rejection of trailing non-whitespace tokens after top-level JSON value. -/
theorem reject_trailing_bytes :
    (Json.parse "[1] x").isOk = false := by
  decide

end KernelVerifiedExamples

end LakeportJson
