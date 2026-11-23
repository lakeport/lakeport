import LakeportEffects.Plugin
import LakeportJson.Codec
/-!
# `LakeportStorage.Sqlite` — Embedded SQLite Facade (Lossless Int64 Wire Contract, Admission & Capabilities)

Typed Lakeport plugin facade (`dev.lakeport.storage`) for embedded SQLite across all 6 targets:
- iOS / macOS: system `SQLite3` (`libsqlite3`) on a dedicated serial `DispatchQueue`
- Android: `android.database.sqlite.SQLiteDatabase` on a dedicated single-thread `ExecutorService`
- Linux: `dlopen("libsqlite3.so.0")` / `libsqlite3.so` on a dedicated worker thread
- Windows: dynamic `winsqlite3.dll` / `sqlite3.dll` on a dedicated worker thread
- Web: injected Wasm SQLite driver contract (`lakeport.sqlite.wasm-driver/2`) with conservative
  capability reporting and explicit `available: false` when absent (zero silent localStorage fallback).

## Versioned integer wire contract
SQLite `INTEGER` values are signed 64-bit two's-complement integers `[-2^63, 2^63 - 1]`, while
Lean's `Int` is unbounded and JSON numbers lose precision beyond IEEE-754 `±(2^53 - 1)` in JS hosts.

- **Wire v1 (`sqlite.*.v1`)**: retains legacy JSON numeric tag `{"t":"int","v":<number>}` and
  numeric `changes`/`lastInsertRowId`. Portable default (`WireVersion.v1` / `V1IntDomain.safe53`,
  enforced on Web JS hosts and conservative fallback) restricts integers to IEEE-754 safe range
  `[-9007199254740991, 9007199254740991]`. Native hosts (Linux/Windows/Apple/Android) advertise
  `v1IntegerDomain = "int64"` (`V1IntDomain.int64`) to preserve exact signed 64-bit integers on
  legacy native V1 clients without breaking native compatibility. Out-of-range or malformed values
  fail closed before execution or publication.
- **Wire v2 (`sqlite.*.v2`)**: uses distinct tag `{"t":"int64","v":"<canonical decimal>"}` and
  canonical decimal strings for `changes` and `lastInsertRowId`, preserving every signed 64-bit
  SQLite integer `[-9223372036854775808, 9223372036854775807]` losslessly across ALL hosts
  (including Web JS/Wasm) and rejecting values outside signed 64-bit bounds.

Kernel proofs in this module cover the pure Lean admission, validation, encoding, and decoding
functions. Native C/C++/Swift/Java/JS adapters, OS APIs, and SQLite engine behavior remain
explicitly inventoried trust boundaries tested separately.
-/
namespace LakeportStorage.Sqlite
open LakeportEffects LakeportJson

def pluginId : String := "dev.lakeport.storage"

/-! ## Explicit Portable Integer Bounds & Wire Version -/

/-- Minimum IEEE-754 portable exact safe integer (`-(2^53 - 1)`), used for Wire v1 admission. -/
def jsSafeIntMin : Int := -9007199254740991

/-- Maximum IEEE-754 portable exact safe integer (`2^53 - 1`), used for Wire v1 admission. -/
def jsSafeIntMax : Int := 9007199254740991

/-- Minimum signed 64-bit SQLite `INTEGER` (`-2^63`). -/
def sqliteInt64Min : Int := -9223372036854775808

/-- Maximum signed 64-bit SQLite `INTEGER` (`2^63 - 1`). -/
def sqliteInt64Max : Int := 9223372036854775807

/-- Maximum positive signed 32-bit `PRAGMA user_version` migration number. -/
def maxMigrationVersion : Nat := 2147483647

/-- Check whether `n` fits in IEEE-754 portable safe integer bounds `±(2^53 - 1)`. -/
def isJsSafeInt (n : Int) : Bool :=
  decide (jsSafeIntMin ≤ n) && decide (n ≤ jsSafeIntMax)

/-- Check whether `n` fits in SQLite signed 64-bit integer bounds `[-2^63, 2^63 - 1]`. -/
def isSqliteInt64 (n : Int) : Bool :=
  decide (sqliteInt64Min ≤ n) && decide (n ≤ sqliteInt64Max)

theorem jsSafeInt_implies_sqliteInt64 (n : Int) (h : isJsSafeInt n = true) :
    isSqliteInt64 n = true := by
  simp only [isJsSafeInt, isSqliteInt64, jsSafeIntMin, jsSafeIntMax,
    sqliteInt64Min, sqliteInt64Max, Bool.and_eq_true] at h ⊢
  have h1 := of_decide_eq_true h.1
  have h2 := of_decide_eq_true h.2
  exact ⟨decide_eq_true (by omega), decide_eq_true (by omega)⟩

/-- Versioned wire contract for SQLite parameter/result codecs. -/
inductive WireVersion where
  /-- Legacy v1 wire contract: numeric `"int"` tag, strictly bounded to `±(2^53 - 1)`. -/
  | v1
  /-- Exact v2 wire contract: canonical decimal string `"int64"` tag, full signed 64-bit range. -/
  | v2
  deriving Repr, DecidableEq, Inhabited

def WireVersion.toNat : WireVersion → Nat
  | .v1 => 1
  | .v2 => 2

def WireVersion.ofNat? : Nat → Option WireVersion
  | 1 => some .v1
  | 2 => some .v2
  | _ => none

def WireVersion.supportsInt : WireVersion → Int → Bool
  | .v1, n => isJsSafeInt n
  | .v2, n => isSqliteInt64 n

def WireVersion.supportsNonNegInt : WireVersion → Nat → Bool
  | .v1, n => isJsSafeInt (Int.ofNat n)
  | .v2, n => isSqliteInt64 (Int.ofNat n)

theorem WireVersion.supportsInt_implies_int64 (wv : WireVersion) (n : Int)
    (h : wv.supportsInt n = true) : isSqliteInt64 n = true := by
  cases wv with
  | v1 => exact jsSafeInt_implies_sqliteInt64 n h
  | v2 => exact h

/-- Explicit host-advertised integer domain for Wire v1 (`{"t":"int","v":<number>}`).
- `.safe53`: IEEE-754 portable safe integers `±(2^53 - 1)` (Web JS hosts and conservative default
  for unverified/legacy hosts).
- `.int64`: Exact signed 64-bit SQLite integers `[-2^63, 2^63 - 1]` (native C/C++/Swift/Java
  hosts that parse and format canonical decimal JSON integer tokens without IEEE-754 double coercion).
Wire v2 (`{"t":"int64","v":"<canonical decimal>"}`) is always lossless signed 64-bit across all hosts. -/
inductive V1IntDomain where
  | safe53
  | int64
  deriving Repr, DecidableEq, Inhabited

def V1IntDomain.supportsInt : V1IntDomain → Int → Bool
  | .safe53, n => isJsSafeInt n
  | .int64, n => isSqliteInt64 n

def V1IntDomain.ofString? : String → Option V1IntDomain
  | "safe53" => some .safe53
  | "int64" => some .int64
  | _ => none

theorem V1IntDomain.supportsInt_implies_int64 (dom : V1IntDomain) (n : Int)
    (h : dom.supportsInt n = true) : isSqliteInt64 n = true := by
  cases dom with
  | safe53 => exact jsSafeInt_implies_sqliteInt64 n h
  | int64 => exact h

/-! ## Canonical Base-10 Signed 64-Bit Integer Codec -/

def isAsciiDigit (c : Char) : Bool :=
  '0' ≤ c && c ≤ '9'

def isAsciiNonZeroDigit (c : Char) : Bool :=
  '1' ≤ c && c ≤ '9'

/-- Canonical ASCII decimal character-list predicate for signed integers of at most 19 digits:
accepts `"0"` or optional `'-'` followed by `[1-9][0-9]{0,18}`. Rejects `"-0"`, leading zeros,
leading `'+'`, whitespace, decimal points, exponents, and empty strings. -/
def isCanonicalInt64Chars : List Char → Bool
  | ['0'] => true
  | '-' :: d :: ds =>
    isAsciiNonZeroDigit d && ds.all isAsciiDigit && decide (ds.length + 1 ≤ 19)
  | d :: ds =>
    isAsciiNonZeroDigit d && ds.all isAsciiDigit && decide (ds.length + 1 ≤ 19)
  | [] => false

def isCanonicalInt64Decimal (s : String) : Bool :=
  isCanonicalInt64Chars s.toList

def parseNatDigitsAux (acc : Nat) : List Char → Nat
  | [] => acc
  | c :: cs => parseNatDigitsAux (acc * 10 + (c.toNat - 0x30)) cs

/-- Parse a canonical base-10 signed 64-bit decimal string into an exact `Int` within
`[sqliteInt64Min, sqliteInt64Max]`. Rejects non-canonical forms (`"-0"`, `"01"`, `"+1"`, `"1.0"`,
whitespace) and any value outside signed 64-bit bounds. -/
def parseCanonicalInt64 (s : String) : Option Int :=
  let cs := s.toList
  if !isCanonicalInt64Chars cs then
    none
  else
    let val : Int :=
      match cs with
      | ['0'] => 0
      | '-' :: ds => -(Int.ofNat (parseNatDigitsAux 0 ds))
      | ds => Int.ofNat (parseNatDigitsAux 0 ds)
    if isSqliteInt64 val then some val else none

/-- Parse a canonical non-negative signed 64-bit decimal string (`0 .. 9223372036854775807`). -/
def parseCanonicalNonNegInt64 (s : String) : Option Nat :=
  match parseCanonicalInt64 s with
  | some v => if v ≥ 0 then some v.toNat else none
  | none => none

/-- Structurally recursive decimal formatter for positive natural numbers with `n < 10 ^ fuel`.
All signed 64-bit integers have `|n| ≤ 2^63 < 10^19`, so `fuel = 19` is exact and reduces
directly inside the Lean kernel without well-founded recursion overhead. -/
def natToDigitCharsFuel : Nat → Nat → List Char
  | 0, _ => []
  | _ + 1, 0 => []
  | fuel + 1, n =>
    if n < 10 then
      [Char.ofNat (0x30 + n)]
    else
      natToDigitCharsFuel fuel (n / 10) ++ [Char.ofNat (0x30 + (n % 10))]

/-- Canonical decimal characters for any `Int` with `|n| < 10^19` (covers all signed 64-bit ints). -/
def intToCanonicalChars (n : Int) : List Char :=
  if n == 0 then ['0']
  else if n < 0 then '-' :: natToDigitCharsFuel 19 n.natAbs
  else natToDigitCharsFuel 19 n.natAbs

/-- Format an `Int` as a canonical signed 64-bit decimal string iff it is within SQLite `int64` bounds. -/
def formatCanonicalInt64? (n : Int) : Option String :=
  if isSqliteInt64 n then
    some (String.ofList (intToCanonicalChars n))
  else
    none

/-- Format a `Nat` as a canonical non-negative signed 64-bit decimal string iff `n ≤ 2^63 - 1`. -/
def formatCanonicalNonNegInt64? (n : Nat) : Option String :=
  formatCanonicalInt64? (Int.ofNat n)

/-! ### Proofs for Canonical Int64 Codec -/

private theorem digit_char_toNat (d : Nat) (hd : d < 10) :
    (Char.ofNat (0x30 + d)).toNat = 0x30 + d := by
  match d with
  | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 => rfl
  | _ + 10 => omega

private theorem digit_char_isAsciiDigit (d : Nat) (hd : d < 10) :
    isAsciiDigit (Char.ofNat (0x30 + d)) = true := by
  match d with
  | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 => rfl
  | _ + 10 => omega

private theorem digit_char_isAsciiNonZeroDigit (d : Nat) (h1 : 1 ≤ d) (hd : d < 10) :
    isAsciiNonZeroDigit (Char.ofNat (0x30 + d)) = true := by
  match d with
  | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 => rfl
  | 0 => omega
  | _ + 10 => omega

private theorem parseNatDigitsAux_append (acc : Nat) (xs ys : List Char) :
    parseNatDigitsAux acc (xs ++ ys) = parseNatDigitsAux (parseNatDigitsAux acc xs) ys := by
  induction xs generalizing acc with
  | nil => rfl
  | cons c cs ih =>
    show parseNatDigitsAux (acc * 10 + (c.toNat - 0x30)) (cs ++ ys) =
         parseNatDigitsAux (parseNatDigitsAux (acc * 10 + (c.toNat - 0x30)) cs) ys
    exact ih (acc * 10 + (c.toNat - 0x30))

private theorem parseNatDigitsAux_natToDigitCharsFuel (fuel n : Nat) (hn : 0 < n) (hlt : n < 10 ^ fuel) :
    parseNatDigitsAux 0 (natToDigitCharsFuel fuel n) = n := by
  induction fuel generalizing n with
  | zero =>
    simp at hlt
    omega
  | succ fuel ih =>
    cases n with
    | zero => omega
    | succ m =>
      unfold natToDigitCharsFuel
      by_cases h10 : m + 1 < 10
      · simp only [h10, ↓reduceIte]
        change 0 * 10 + ((Char.ofNat (0x30 + (m + 1))).toNat - 0x30) = m + 1
        have htn := digit_char_toNat (m + 1) h10
        omega
      · simp only [h10, ↓reduceIte]
        rw [parseNatDigitsAux_append]
        have hq_pos : 0 < (m + 1) / 10 := by omega
        have hq_lt : (m + 1) / 10 < 10 ^ fuel := by
          have hpow : 10 ^ (fuel + 1) = 10 ^ fuel * 10 := Nat.pow_succ 10 fuel
          omega
        rw [ih ((m + 1) / 10) hq_pos hq_lt]
        change (m + 1) / 10 * 10 + ((Char.ofNat (0x30 + (m + 1) % 10)).toNat - 0x30) = m + 1
        have hrem : (m + 1) % 10 < 10 := Nat.mod_lt _ (by decide)
        have htn := digit_char_toNat ((m + 1) % 10) hrem
        omega

private theorem natToDigitCharsFuel_shape (fuel n : Nat) (hn : 0 < n) (hlt : n < 10 ^ fuel) :
    ∃ d ds, natToDigitCharsFuel fuel n = d :: ds ∧
      isAsciiNonZeroDigit d = true ∧ ds.all isAsciiDigit = true ∧ ds.length + 1 ≤ fuel := by
  induction fuel generalizing n with
  | zero =>
    simp at hlt
    omega
  | succ fuel ih =>
    cases n with
    | zero => omega
    | succ m =>
      unfold natToDigitCharsFuel
      by_cases h10 : m + 1 < 10
      · simp only [h10, ↓reduceIte]
        refine ⟨Char.ofNat (0x30 + (m + 1)), [], rfl,
          digit_char_isAsciiNonZeroDigit (m + 1) (by omega) h10, rfl, by simp⟩
      · simp only [h10, ↓reduceIte]
        have hq_pos : 0 < (m + 1) / 10 := by omega
        have hq_lt : (m + 1) / 10 < 10 ^ fuel := by
          have hpow : 10 ^ (fuel + 1) = 10 ^ fuel * 10 := Nat.pow_succ 10 fuel
          omega
        rcases ih ((m + 1) / 10) hq_pos hq_lt with ⟨d, ds, heq, hd, hds, hlen⟩
        rw [heq]
        refine ⟨d, ds ++ [Char.ofNat (0x30 + (m + 1) % 10)], rfl, hd, ?_, ?_⟩
        · simp [List.all_append, hds, digit_char_isAsciiDigit ((m + 1) % 10) (Nat.mod_lt _ (by decide))]
        · simp only [List.length_append, List.length_singleton]
          omega

private theorem nonZero_ne_zero_char (d : Char) (hd : isAsciiNonZeroDigit d = true) : d ≠ '0' := by
  intro heq
  subst heq
  simp [isAsciiNonZeroDigit] at hd

private theorem nonZero_ne_minus_char (d : Char) (hd : isAsciiNonZeroDigit d = true) : d ≠ '-' := by
  intro heq
  subst heq
  simp [isAsciiNonZeroDigit] at hd

theorem parseCanonicalInt64_in_bounds (s : String) (v : Int)
    (h : parseCanonicalInt64 s = some v) : isSqliteInt64 v = true := by
  unfold parseCanonicalInt64 at h
  cases hc : isCanonicalInt64Chars s.toList with
  | false => simp [hc] at h
  | true =>
    simp only [hc, Bool.not_true, Bool.false_eq_true, ↓reduceIte] at h
    generalize hval :
      (match s.toList with
       | ['0'] => (0 : Int)
       | '-' :: ds => -(Int.ofNat (parseNatDigitsAux 0 ds))
       | ds => Int.ofNat (parseNatDigitsAux 0 ds)) = val at h
    cases hb : isSqliteInt64 val with
    | false => simp [hb] at h
    | true =>
      simp only [hb, ↓reduceIte, Option.some.injEq] at h
      subst h
      exact hb

theorem formatCanonicalInt64_in_bounds (n : Int) (s : String)
    (h : formatCanonicalInt64? n = some s) : isSqliteInt64 n = true := by
  unfold formatCanonicalInt64? at h
  cases hb : isSqliteInt64 n with
  | true => rfl
  | false => simp [hb] at h

private theorem isCanonicalInt64Chars_pos (d : Char) (ds : List Char)
    (h0 : d ≠ '0') (hm : d ≠ '-') (hd : isAsciiNonZeroDigit d = true)
    (hds : ds.all isAsciiDigit = true) (hlen : ds.length ≤ 18) :
    isCanonicalInt64Chars (d :: ds) = true := by
  unfold isCanonicalInt64Chars
  split
  · rename_i heq; injection heq with h1 _; exact absurd h1 h0
  · rename_i d' ds' heq; injection heq with h1 _; exact absurd h1 hm
  · rename_i d' ds' heq
    injection heq with h1 h2
    subst h1; subst h2
    simp [hd, hds, hlen]
  · contradiction

private theorem match_pos_digits_eq (d : Char) (ds : List Char)
    (h0 : d ≠ '0') (hm : d ≠ '-') :
    (match d :: ds with
     | ['0'] => (0 : Int)
     | '-' :: ds' => -(Int.ofNat (parseNatDigitsAux 0 ds'))
     | ds' => Int.ofNat (parseNatDigitsAux 0 ds')) =
    Int.ofNat (parseNatDigitsAux 0 (d :: ds)) := by
  split
  · rename_i heq; injection heq with h1 _; exact absurd h1 h0
  · rename_i ds' heq; injection heq with h1 _; exact absurd h1 hm
  · rfl

/-- Universal roundtrip theorem: every signed 64-bit integer formatted by `formatCanonicalInt64?`
parses back identically via `parseCanonicalInt64`. -/
theorem parseCanonicalInt64_formatCanonicalInt64 (n : Int) (s : String)
    (hfmt : formatCanonicalInt64? n = some s) :
    parseCanonicalInt64 s = some n := by
  have hb : isSqliteInt64 n = true := formatCanonicalInt64_in_bounds n s hfmt
  unfold formatCanonicalInt64? at hfmt
  rw [hb] at hfmt
  simp only [↓reduceIte, Option.some.injEq] at hfmt
  subst hfmt
  have hbounds : sqliteInt64Min ≤ n ∧ n ≤ sqliteInt64Max := by
    simpa [isSqliteInt64, Bool.and_eq_true, decide_eq_true_eq] using hb
  unfold parseCanonicalInt64
  rw [String.toList_ofList]
  by_cases h0 : n = 0
  · subst h0
    decide
  · have hpos_abs : 0 < n.natAbs := Int.natAbs_pos.mpr h0
    have habs_lt : n.natAbs < 10 ^ 19 := by
      simp only [sqliteInt64Min, sqliteInt64Max] at hbounds
      omega
    rcases natToDigitCharsFuel_shape 19 n.natAbs hpos_abs habs_lt with ⟨d, ds, hshape, hd, hds, hlen'⟩
    have hparse := parseNatDigitsAux_natToDigitCharsFuel 19 n.natAbs hpos_abs habs_lt
    rw [hshape] at hparse
    have hd_ne_zero : d ≠ '0' := nonZero_ne_zero_char d hd
    have hd_ne_minus : d ≠ '-' := nonZero_ne_minus_char d hd
    by_cases hneg : n < 0
    · have hchars : intToCanonicalChars n = '-' :: d :: ds := by
        have hbeq : (n == 0) = false := beq_false_of_ne h0
        simp [intToCanonicalChars, hbeq, hneg, hshape]
      rw [hchars]
      have hcanon : isCanonicalInt64Chars ('-' :: d :: ds) = true := by
        simp [isCanonicalInt64Chars, hd, hds]
        omega
      have hneg_eq : -(Int.ofNat n.natAbs) = n := by
        cases n with
        | ofNat k => exact absurd hneg (Int.not_lt.mpr (Int.natCast_nonneg k))
        | negSucc k => rfl
      simp only [hcanon, Bool.not_true, Bool.false_eq_true, ↓reduceIte]
      change (if isSqliteInt64 (-(Int.ofNat (parseNatDigitsAux 0 (d :: ds)))) = true then
        some (-(Int.ofNat (parseNatDigitsAux 0 (d :: ds)))) else none) = some n
      rw [hparse, hneg_eq, hb]
      rfl
    · have hchars : intToCanonicalChars n = d :: ds := by
        have hbeq : (n == 0) = false := beq_false_of_ne h0
        simp [intToCanonicalChars, hbeq, hneg, hshape]
      rw [hchars]
      have hpos_eq : Int.ofNat n.natAbs = n := by
        cases n with
        | ofNat k => rfl
        | negSucc k => exact absurd (Int.negSucc_lt_zero k) hneg
      have hcanon : isCanonicalInt64Chars (d :: ds) = true :=
        isCanonicalInt64Chars_pos d ds hd_ne_zero hd_ne_minus hd hds (by omega)
      simp only [hcanon, Bool.not_true, Bool.false_eq_true, ↓reduceIte]
      rw [match_pos_digits_eq d ds hd_ne_zero hd_ne_minus, hparse, hpos_eq, hb]
      rfl

/-! ## Strict Base64 Validation for `SqlValue.blob` -/

/-- RFC 4648 base64 sextet value (`0..63`) for data characters, `none` otherwise. -/
def base64CharVal? (c : Char) : Option Nat :=
  if 'A' ≤ c && c ≤ 'Z' then some (c.toNat - 0x41)
  else if 'a' ≤ c && c ≤ 'z' then some (c.toNat - 0x61 + 26)
  else if '0' ≤ c && c ≤ '9' then some (c.toNat - 0x30 + 52)
  else if c == '+' then some 62
  else if c == '/' then some 63
  else none

def isBase64DataChar (c : Char) : Bool :=
  (base64CharVal? c).isSome

def validBase64Body : List Char → Bool
  | [] => true
  | [c1, c2, '=', '='] =>
    match base64CharVal? c1, base64CharVal? c2 with
    | some _, some v2 => v2 % 16 == 0
    | _, _ => false
  | [c1, c2, c3, '='] =>
    match base64CharVal? c1, base64CharVal? c2, base64CharVal? c3 with
    | some _, some _, some v3 => v3 % 4 == 0
    | _, _, _ => false
  | c1 :: c2 :: c3 :: c4 :: rest =>
    isBase64DataChar c1 && isBase64DataChar c2 && isBase64DataChar c3 && isBase64DataChar c4 &&
    validBase64Body rest
  | _ => false

/-- Strict RFC 4648 base64 validator (empty string allowed for 0-byte BLOBs; no whitespace,
corrupt padding, or non-zero canonical padding bits). -/
def isValidBase64 (s : String) : Bool :=
  validBase64Body s.toList

/-! ## Typed `SqlValue` & Versioned Checked Codecs -/

inductive SqlValue where
  | null
  | integer (v : Int)
  | real (v : JsonNumber)
  | text (v : String)
  | blob (base64 : String)
  deriving Repr, DecidableEq, Inhabited

/-- Check whether a `SqlValue` is admissible under the specified `WireVersion`. -/
def SqlValue.validFor (wv : WireVersion) : SqlValue → Bool
  | .null => true
  | .integer v => wv.supportsInt v
  | .real _ => true
  | .text _ => true
  | .blob b64 => isValidBase64 b64

/-- Check whether a `SqlValue` is admissible under Wire v1 with an explicit host `V1IntDomain`. -/
def SqlValue.validForV1Domain (dom : V1IntDomain) : SqlValue → Bool
  | .null => true
  | .integer v => dom.supportsInt v
  | .real _ => true
  | .text _ => true
  | .blob b64 => isValidBase64 b64

/-- Check that a list of JSON object key-value pairs contains no duplicate keys. -/
def listHasNoDuplicateKeys : List (String × Json) → Bool
  | [] => true
  | (k, _) :: rest => !rest.any (fun kv => kv.1 == k) && listHasNoDuplicateKeys rest

/-- Check that `j` is a JSON object with no duplicate keys. -/
def objHasNoDuplicateKeys : Json → Bool
  | .obj fields => listHasNoDuplicateKeys fields.toList
  | _ => false

/-- Pure structural field lookup on a JSON object (first matching key). -/
def objField? (j : Json) (key : String) : Option Json :=
  match j with
  | .obj fields =>
    match fields.toList.find? (fun kv => kv.1 == key) with
    | some (_, v) => some v
    | none => none
  | _ => none

/-- Checked encoder for `SqlValue` under `WireVersion`. Refuses unsafe/out-of-bounds integers and
malformed base64 before producing wire JSON. -/
def SqlValue.encodeJsonChecked (wv : WireVersion) : SqlValue → Except PluginError Json
  | .null => .ok (Json.mkObj [("t", .str "null")])
  | .integer v =>
    match wv with
    | .v1 =>
      if isJsSafeInt v then
        .ok (Json.mkObj [("t", .str "int"), ("v", .num (JsonNumber.fromInt v))])
      else
        .error ⟨.invalidArgs, "SQLite integer outside wire v1 IEEE-754 safe range ±(2^53 - 1); use wire v2"⟩
    | .v2 =>
      match formatCanonicalInt64? v with
      | some dec => .ok (Json.mkObj [("t", .str "int64"), ("v", .str dec)])
      | none => .error ⟨.invalidArgs, "SQLite integer outside signed 64-bit bounds [-2^63, 2^63 - 1]"⟩
  | .real v => .ok (Json.mkObj [("t", .str "real"), ("v", .num v)])
  | .text v => .ok (Json.mkObj [("t", .str "text"), ("v", .str v)])
  | .blob b64 =>
    if isValidBase64 b64 then
      .ok (Json.mkObj [("t", .str "blob"), ("v", .str b64)])
    else
      .error ⟨.invalidArgs, "SQLite blob payload is not valid RFC 4648 base64"⟩

/-- Checked encoder for `SqlValue` under Wire v1 with an explicit host `V1IntDomain`.
Native hosts advertising `v1IntegerDomain = "int64"` preserve exact signed 64-bit integers on V1
without breaking legacy native V1 clients; Web hosts enforce `safe53`. -/
def SqlValue.encodeJsonCheckedV1Domain (dom : V1IntDomain) : SqlValue → Except PluginError Json
  | .null => .ok (Json.mkObj [("t", .str "null")])
  | .integer v =>
    if dom.supportsInt v then
      .ok (Json.mkObj [("t", .str "int"), ("v", .num (JsonNumber.fromInt v))])
    else
      .error ⟨.invalidArgs, "SQLite integer outside host wire v1 integer domain"⟩
  | .real v => .ok (Json.mkObj [("t", .str "real"), ("v", .num v)])
  | .text v => .ok (Json.mkObj [("t", .str "text"), ("v", .str v)])
  | .blob b64 =>
    if isValidBase64 b64 then
      .ok (Json.mkObj [("t", .str "blob"), ("v", .str b64)])
    else
      .error ⟨.invalidArgs, "SQLite blob payload is not valid RFC 4648 base64"⟩

/-- Checked, fail-closed decoder for `SqlValue` under `WireVersion`. Never coerces unknown tags,
duplicate keys, non-null `v` on `null` tags, out-of-bounds integers, non-canonical decimal strings,
fractional numbers, or invalid base64 to `.null`. -/
def SqlValue.decodeJsonChecked (wv : WireVersion) (j : Json) : Option SqlValue :=
  if !objHasNoDuplicateKeys j then none
  else
  match objField? j "t" with
  | some (.str "null") =>
    match objField? j "v" with
    | none => some .null
    | some .null => some .null
    | some _ => none
  | some (.str "int") =>
    match wv with
    | .v1 =>
      match objField? j "v" with
      | some (.num n) =>
        if n.exponent == 0 && isJsSafeInt n.mantissa then
          some (.integer n.mantissa)
        else
          none
      | _ => none
    | .v2 => none
  | some (.str "int64") =>
    match wv with
    | .v1 => none
    | .v2 =>
      match objField? j "v" with
      | some (.str s) => (parseCanonicalInt64 s).map SqlValue.integer
      | _ => none
  | some (.str "real") =>
    match objField? j "v" with
    | some (.num n) => some (.real n)
    | _ => none
  | some (.str "text") =>
    match objField? j "v" with
    | some (.str s) => some (.text s)
    | _ => none
  | some (.str "blob") =>
    match objField? j "v" with
    | some (.str s) => if isValidBase64 s then some (.blob s) else none
    | _ => none
  | _ => none

/-- Checked, fail-closed decoder for `SqlValue` under Wire v1 with an explicit host `V1IntDomain`. -/
def SqlValue.decodeJsonCheckedV1Domain (dom : V1IntDomain) (j : Json) : Option SqlValue :=
  if !objHasNoDuplicateKeys j then none
  else
  match objField? j "t" with
  | some (.str "null") =>
    match objField? j "v" with
    | none => some .null
    | some .null => some .null
    | some _ => none
  | some (.str "int") =>
    match objField? j "v" with
    | some (.num n) =>
      if n.exponent == 0 && dom.supportsInt n.mantissa then
        some (.integer n.mantissa)
      else
        none
    | _ => none
  | some (.str "real") =>
    match objField? j "v" with
    | some (.num n) => some (.real n)
    | _ => none
  | some (.str "text") =>
    match objField? j "v" with
    | some (.str s) => some (.text s)
    | _ => none
  | some (.str "blob") =>
    match objField? j "v" with
    | some (.str s) => if isValidBase64 s then some (.blob s) else none
    | _ => none
  | _ => none

/-- Legacy total V1 JSON encoder retained for `PluginMethod` signature compatibility; callers should
prefer `SqlValue.encodeJsonChecked` / `queryChecked` / `execChecked` / `transactionChecked`.
Native hosts reject any out-of-range integer on V1 before execution. -/
def SqlValue.encodeJson : SqlValue → Json
  | .null => Json.mkObj [("t", LakeportJson.toJson "null")]
  | .integer v => Json.mkObj [("t", LakeportJson.toJson "int"), ("v", LakeportJson.toJson v)]
  | .real v => Json.mkObj [("t", LakeportJson.toJson "real"), ("v", Json.num v)]
  | .text v => Json.mkObj [("t", LakeportJson.toJson "text"), ("v", LakeportJson.toJson v)]
  | .blob b64 => Json.mkObj [("t", LakeportJson.toJson "blob"), ("v", LakeportJson.toJson b64)]

/-- Total V2 JSON encoder for `PluginMethod` signature compatibility; callers should prefer
`SqlValue.encodeJsonChecked .v2` / `queryChecked .v2`. Out-of-int64 values preserve full decimal
representation via `toString` (never fuel-truncated modulo 10^19) so every host fails closed before
execution. -/
def SqlValue.encodeJsonV2 : SqlValue → Json
  | .null => Json.mkObj [("t", .str "null")]
  | .integer v =>
    let dec := (formatCanonicalInt64? v).getD (toString v)
    Json.mkObj [("t", .str "int64"), ("v", .str dec)]
  | .real v => Json.mkObj [("t", .str "real"), ("v", .num v)]
  | .text v => Json.mkObj [("t", .str "text"), ("v", .str v)]
  | .blob b64 => Json.mkObj [("t", .str "blob"), ("v", .str b64)]

/-- Legacy total V1 decoder wrapper (prefer fail-closed `SqlValue.decodeJsonChecked`). -/
def SqlValue.decodeJson (j : Json) : SqlValue :=
  (SqlValue.decodeJsonChecked .v1 j).getD .null

theorem SqlValue.encodeJsonChecked_requires_valid (wv : WireVersion) (v : SqlValue) (j : Json)
    (h : SqlValue.encodeJsonChecked wv v = .ok j) :
    v.validFor wv = true := by
  cases v with
  | null => rfl
  | integer n =>
    cases wv with
    | v1 =>
      simp only [SqlValue.encodeJsonChecked] at h
      split at h
      · simpa [SqlValue.validFor, WireVersion.supportsInt]
      · cases h
    | v2 =>
      simp only [SqlValue.encodeJsonChecked] at h
      cases hf : formatCanonicalInt64? n with
      | none => rw [hf] at h; cases h
      | some dec =>
        have hb := formatCanonicalInt64_in_bounds n dec hf
        simpa [SqlValue.validFor, WireVersion.supportsInt] using hb
  | real r => rfl
  | text s => rfl
  | blob b64 =>
    simp only [SqlValue.encodeJsonChecked] at h
    split at h
    · simpa [SqlValue.validFor]
    · cases h

theorem SqlValue.encodeJsonCheckedV1Domain_requires_valid (dom : V1IntDomain) (v : SqlValue) (j : Json)
    (h : SqlValue.encodeJsonCheckedV1Domain dom v = .ok j) :
    v.validForV1Domain dom = true := by
  cases v with
  | null => rfl
  | integer n =>
    simp only [SqlValue.encodeJsonCheckedV1Domain] at h
    split at h
    · simpa [SqlValue.validForV1Domain]
    · cases h
  | real r => rfl
  | text s => rfl
  | blob b64 =>
    simp only [SqlValue.encodeJsonCheckedV1Domain] at h
    split at h
    · simpa [SqlValue.validForV1Domain]
    · cases h

theorem SqlValue.decodeJsonChecked_in_bounds (wv : WireVersion) (j : Json) (v : SqlValue)
    (h : SqlValue.decodeJsonChecked wv j = some v) :
    v.validFor wv = true := by
  unfold SqlValue.decodeJsonChecked at h
  cases hdup : objHasNoDuplicateKeys j with
  | false => simp [hdup] at h
  | true =>
    simp only [hdup, Bool.not_true, Bool.false_eq_true, ↓reduceIte] at h
    cases ht : objField? j "t" with
    | none => rw [ht] at h; cases h
    | some tv =>
      rw [ht] at h
      cases tv with
      | str tag =>
        by_cases hnull : tag = "null"
        · subst hnull
          cases hv : objField? j "v" with
          | none => simp [hv] at h; subst h; rfl
          | some vv =>
            rw [hv] at h
            cases vv with
            | null => simp at h; subst h; rfl
            | _ => cases h
        · by_cases hint : tag = "int"
          · subst hint
            cases wv with
            | v1 =>
              simp only [] at h
              cases hv : objField? j "v" with
              | none => rw [hv] at h; cases h
              | some vv =>
                rw [hv] at h
                cases vv with
                | num n =>
                  simp only [] at h
                  split at h
                  · rename_i hc
                    simp only [Option.some.injEq] at h
                    subst h
                    simp only [Bool.and_eq_true] at hc
                    simpa [SqlValue.validFor, WireVersion.supportsInt] using hc.2
                  · cases h
                | _ => cases h
            | v2 => cases h
          · by_cases hint64 : tag = "int64"
            · subst hint64
              cases wv with
              | v1 => cases h
              | v2 =>
                simp only [] at h
                cases hv : objField? j "v" with
                | none => rw [hv] at h; cases h
                | some vv =>
                  rw [hv] at h
                  cases vv with
                  | str s =>
                    simp only [Option.map_eq_some_iff] at h
                    rcases h with ⟨n, hp, rfl⟩
                    exact parseCanonicalInt64_in_bounds s n hp
                  | _ => cases h
            · by_cases hreal : tag = "real"
              · subst hreal
                simp only [] at h
                cases hv : objField? j "v" with
                | none => rw [hv] at h; cases h
                | some vv =>
                  rw [hv] at h
                  cases vv with
                  | num n => simp at h; subst h; rfl
                  | _ => cases h
              · by_cases htext : tag = "text"
                · subst htext
                  simp only [] at h
                  cases hv : objField? j "v" with
                  | none => rw [hv] at h; cases h
                  | some vv =>
                    rw [hv] at h
                    cases vv with
                    | str s => simp at h; subst h; rfl
                    | _ => cases h
                · by_cases hblob : tag = "blob"
                  · subst hblob
                    simp only [] at h
                    cases hv : objField? j "v" with
                    | none => rw [hv] at h; cases h
                    | some vv =>
                      rw [hv] at h
                      cases vv with
                      | str s =>
                        simp only [] at h
                        split at h
                        · simp only [Option.some.injEq] at h; subst h; simpa [SqlValue.validFor]
                        · cases h
                      | _ => cases h
                  · simp [hnull, hint, hint64, hreal, htext, hblob] at h
      | _ => cases h

theorem SqlValue.decodeJsonCheckedV1Domain_in_bounds (dom : V1IntDomain) (j : Json) (v : SqlValue)
    (h : SqlValue.decodeJsonCheckedV1Domain dom j = some v) :
    v.validForV1Domain dom = true := by
  unfold SqlValue.decodeJsonCheckedV1Domain at h
  cases hdup : objHasNoDuplicateKeys j with
  | false => simp [hdup] at h
  | true =>
    simp only [hdup, Bool.not_true, Bool.false_eq_true, ↓reduceIte] at h
    cases ht : objField? j "t" with
    | none => rw [ht] at h; cases h
    | some tv =>
      rw [ht] at h
      cases tv with
      | str tag =>
        by_cases hnull : tag = "null"
        · subst hnull
          cases hv : objField? j "v" with
          | none => simp [hv] at h; subst h; rfl
          | some vv =>
            rw [hv] at h
            cases vv with
            | null => simp at h; subst h; rfl
            | _ => cases h
        · by_cases hint : tag = "int"
          · subst hint
            cases hv : objField? j "v" with
            | none => rw [hv] at h; cases h
            | some vv =>
              rw [hv] at h
              cases vv with
              | num n =>
                simp only [] at h
                split at h
                · rename_i hc
                  simp only [Option.some.injEq] at h
                  subst h
                  simp only [Bool.and_eq_true] at hc
                  simpa [SqlValue.validForV1Domain] using hc.2
                · cases h
              | _ => cases h
          · by_cases hreal : tag = "real"
            · subst hreal
              cases hv : objField? j "v" with
              | none => rw [hv] at h; cases h
              | some vv =>
                rw [hv] at h
                cases vv with
                | num n => simp at h; subst h; rfl
                | _ => cases h
            · by_cases htext : tag = "text"
              · subst htext
                cases hv : objField? j "v" with
                | none => rw [hv] at h; cases h
                | some vv =>
                  rw [hv] at h
                  cases vv with
                  | str s => simp at h; subst h; rfl
                  | _ => cases h
              · by_cases hblob : tag = "blob"
                · subst hblob
                  cases hv : objField? j "v" with
                  | none => rw [hv] at h; cases h
                  | some vv =>
                    rw [hv] at h
                    cases vv with
                    | str s =>
                      simp only [] at h
                      split at h
                      · simp only [Option.some.injEq] at h; subst h; simpa [SqlValue.validForV1Domain]
                      · cases h
                    | _ => cases h
                · simp [hnull, hint, hreal, htext, hblob] at h
      | _ => cases h

/-- Universal codec roundtrip theorem: every `SqlValue` admitted and encoded by
`SqlValue.encodeJsonChecked` decodes back identically under the same `WireVersion`. -/
theorem SqlValue.decodeJsonChecked_encodeJsonChecked (wv : WireVersion) (v : SqlValue) (j : Json)
    (h : SqlValue.encodeJsonChecked wv v = .ok j) :
    SqlValue.decodeJsonChecked wv j = some v := by
  cases v with
  | null =>
    simp only [SqlValue.encodeJsonChecked, Except.ok.injEq] at h
    subst h
    rfl
  | integer n =>
    cases wv with
    | v1 =>
      simp only [SqlValue.encodeJsonChecked] at h
      split at h
      · rename_i hsafe
        simp only [Except.ok.injEq] at h
        subst h
        simp [SqlValue.decodeJsonChecked, objHasNoDuplicateKeys, listHasNoDuplicateKeys,
          objField?, Json.mkObj, JsonNumber.fromInt, hsafe]
      · cases h
    | v2 =>
      simp only [SqlValue.encodeJsonChecked] at h
      cases hf : formatCanonicalInt64? n with
      | none => rw [hf] at h; cases h
      | some dec =>
        rw [hf] at h
        simp only [Except.ok.injEq] at h
        subst h
        have hrt := parseCanonicalInt64_formatCanonicalInt64 n dec hf
        simp [SqlValue.decodeJsonChecked, objHasNoDuplicateKeys, listHasNoDuplicateKeys,
          objField?, Json.mkObj, hrt]
  | real r =>
    simp only [SqlValue.encodeJsonChecked, Except.ok.injEq] at h
    subst h
    simp [SqlValue.decodeJsonChecked, objHasNoDuplicateKeys, listHasNoDuplicateKeys,
      objField?, Json.mkObj]
  | text s =>
    simp only [SqlValue.encodeJsonChecked, Except.ok.injEq] at h
    subst h
    simp [SqlValue.decodeJsonChecked, objHasNoDuplicateKeys, listHasNoDuplicateKeys,
      objField?, Json.mkObj]
  | blob b64 =>
    simp only [SqlValue.encodeJsonChecked] at h
    split at h
    · rename_i hb64
      simp only [Except.ok.injEq] at h
      subst h
      simp [SqlValue.decodeJsonChecked, objHasNoDuplicateKeys, listHasNoDuplicateKeys,
        objField?, Json.mkObj, hb64]
    · cases h

/-- Universal roundtrip theorem for Wire v1 under an explicit host `V1IntDomain` (`.safe53` or
`.int64`). -/
theorem SqlValue.decodeJsonCheckedV1Domain_encodeJsonCheckedV1Domain (dom : V1IntDomain)
    (v : SqlValue) (j : Json)
    (h : SqlValue.encodeJsonCheckedV1Domain dom v = .ok j) :
    SqlValue.decodeJsonCheckedV1Domain dom j = some v := by
  cases v with
  | null =>
    simp only [SqlValue.encodeJsonCheckedV1Domain, Except.ok.injEq] at h
    subst h
    rfl
  | integer n =>
    simp only [SqlValue.encodeJsonCheckedV1Domain] at h
    split at h
    · rename_i hdom
      simp only [Except.ok.injEq] at h
      subst h
      simp [SqlValue.decodeJsonCheckedV1Domain, objHasNoDuplicateKeys, listHasNoDuplicateKeys,
        objField?, Json.mkObj, JsonNumber.fromInt, hdom]
    · cases h
  | real r =>
    simp only [SqlValue.encodeJsonCheckedV1Domain, Except.ok.injEq] at h
    subst h
    simp [SqlValue.decodeJsonCheckedV1Domain, objHasNoDuplicateKeys, listHasNoDuplicateKeys,
      objField?, Json.mkObj]
  | text s =>
    simp only [SqlValue.encodeJsonCheckedV1Domain, Except.ok.injEq] at h
    subst h
    simp [SqlValue.decodeJsonCheckedV1Domain, objHasNoDuplicateKeys, listHasNoDuplicateKeys,
      objField?, Json.mkObj]
  | blob b64 =>
    simp only [SqlValue.encodeJsonCheckedV1Domain] at h
    split at h
    · rename_i hb64
      simp only [Except.ok.injEq] at h
      subst h
      simp [SqlValue.decodeJsonCheckedV1Domain, objHasNoDuplicateKeys, listHasNoDuplicateKeys,
        objField?, Json.mkObj, hb64]
    · cases h

/-! ## Database Name & Request Structures -/

def isDbNameChar (c : Char) : Bool :=
  ('a' ≤ c && c ≤ 'z') || ('A' ≤ c && c ≤ 'Z') || ('0' ≤ c && c ≤ '9') ||
  c == '.' || c == '_' || c == '-'

/-- Valid logical database name: either `":memory:"` or 1..64 safe ASCII chars with no `..` traversal
and not `"."`. -/
def validDbName (name : String) : Bool :=
  if name == ":memory:" then true
  else if name == "." then false
  else
    let cs := name.toList
    !cs.isEmpty && cs.length ≤ 64 && cs.all isDbNameChar &&
    !(cs.zip (cs.drop 1)).any (fun (a, b) => a == '.' && b == '.')

theorem db_name_accepts_memory : validDbName ":memory:" = true := by decide
theorem db_name_accepts_app_db : validDbName "app_state.db" = true := by decide
theorem db_name_rejects_traversal : validDbName "../etc/passwd" = false := by decide
theorem db_name_rejects_slash : validDbName "sub/app.db" = false := by decide
theorem db_name_rejects_backslash : validDbName "sub\\app.db" = false := by decide
theorem db_name_rejects_empty : validDbName "" = false := by decide
theorem db_name_rejects_dot : validDbName "." = false := by decide

/-- Conservative host SQLite capability declaration. Defaults fail closed (`asyncWorker := false`,
`exactInt64 := false`, `v1IntDomain := .safe53`, `supportedWireVersions := []`). Note: on Web, a
driver's declared probe metadata is a trusted declaration (`capabilityProvenance = "driver_declared"`),
not empirical proof of SQLite conformance. -/
structure Capability where
  available : Bool
  backend : String
  sqliteVersion : String := ""
  walSupported : Bool := false
  persistent : Bool := false
  asyncWorker : Bool := false
  exactInt64 : Bool := false
  v1IntDomain : V1IntDomain := .safe53
  supportedWireVersions : List Nat := []
  capabilityProvenance : String := "unverified"
  unavailabilityReason : String := ""
  note : String := ""
  deriving Repr, DecidableEq, Inhabited

/-- Check whether `cap` explicitly supports wire contract `wv`.
- Wire v1 requires `available = true` and (`1 ∈ supportedWireVersions`).
- Wire v2 requires `available = true`, `exactInt64 = true`, and (`2 ∈ supportedWireVersions`). -/
def Capability.supportsWire (c : Capability) : WireVersion → Bool
  | .v1 => c.available && c.supportedWireVersions.contains 1
  | .v2 => c.available && c.exactInt64 && c.supportedWireVersions.contains 2

/-- Select the highest supported wire version (`v2` preferred over `v1` when negotiated). -/
def Capability.selectWireVersion (c : Capability) : Option WireVersion :=
  if c.supportsWire .v2 then some .v2
  else if c.supportsWire .v1 then some .v1
  else none

structure OpenRequest where
  dbName : String
  readOnly : Bool := false
  walMode : Bool := true
  busyTimeoutMs : Nat := 5000
  deriving Repr, DecidableEq, Inhabited

def OpenRequest.valid (r : OpenRequest) : Bool :=
  validDbName r.dbName && r.busyTimeoutMs ≤ 60000

structure Statement where
  sql : String
  params : List SqlValue := []
  deriving Repr, DecidableEq, Inhabited

def Statement.validFor (wv : WireVersion) (s : Statement) : Bool :=
  !s.sql.isEmpty && s.sql.utf8ByteSize ≤ 262144 && s.params.length ≤ 256 &&
  s.params.all (SqlValue.validFor wv)

/-- Default statement validity requires non-empty bounded SQL, bounded param count, and every param
within SQLite signed 64-bit / valid base64 bounds. -/
def Statement.valid (s : Statement) : Bool :=
  s.validFor .v2

def encodeSqlValueListChecked (wv : WireVersion) : List SqlValue → Except PluginError (List Json)
  | [] => .ok []
  | v :: vs => do
    let j ← SqlValue.encodeJsonChecked wv v
    let js ← encodeSqlValueListChecked wv vs
    pure (j :: js)

def Statement.encodeJsonChecked (wv : WireVersion) (s : Statement) : Except PluginError Json := do
  if s.sql.isEmpty || s.sql.utf8ByteSize > 262144 || s.params.length > 256 then
    .error ⟨.invalidArgs, "invalid SQLite statement length or parameter count"⟩
  else
    let encodedParams ← encodeSqlValueListChecked wv s.params
    .ok (Json.mkObj [
      ("sql", .str s.sql),
      ("params", .arr encodedParams.toArray)
    ])

def Statement.encodeJson (s : Statement) : Json :=
  Json.mkObj [
    ("sql", LakeportJson.toJson s.sql),
    ("params", Json.arr (s.params.map SqlValue.encodeJson).toArray)
  ]

def Statement.encodeJsonV2 (s : Statement) : Json :=
  Json.mkObj [
    ("sql", LakeportJson.toJson s.sql),
    ("params", Json.arr (s.params.map SqlValue.encodeJsonV2).toArray)
  ]

structure Migration where
  version : Nat
  name : String
  statements : List String
  deriving Repr, DecidableEq, Inhabited

/-- Verify migrations have strictly positive, strictly increasing versions (within signed 32-bit
`PRAGMA user_version` bounds) and non-empty SQL statements. -/
def validMigrations : List Migration → Bool
  | [] => true
  | m :: ms =>
      let rec go (prev : Nat) : List Migration → Bool
        | [] => true
        | cur :: rest =>
            cur.version > prev && cur.version ≤ maxMigrationVersion &&
            !cur.name.isEmpty && !cur.statements.isEmpty &&
            cur.statements.all (fun s => !s.isEmpty && s.utf8ByteSize ≤ 262144) &&
            go cur.version rest
      m.version > 0 && m.version ≤ maxMigrationVersion &&
      !m.name.isEmpty && !m.statements.isEmpty &&
      m.statements.all (fun s => !s.isEmpty && s.utf8ByteSize ≤ 262144) &&
      go m.version ms

/-- Return only migrations whose version is strictly greater than `currentVersion`. -/
def pendingMigrations (currentVersion : Nat) (migrations : List Migration) : List Migration :=
  migrations.filter (fun m => m.version > currentVersion)

theorem valid_migrations_ordered :
    validMigrations [
      { version := 1, name := "init", statements := ["CREATE TABLE kv (k TEXT PRIMARY KEY, v TEXT)"] },
      { version := 2, name := "idx", statements := ["CREATE INDEX idx_kv ON kv(k)"] }
    ] = true := by decide

theorem valid_migrations_rejects_duplicate :
    validMigrations [
      { version := 1, name := "a", statements := ["SELECT 1"] },
      { version := 1, name := "b", statements := ["SELECT 2"] }
    ] = false := by decide

theorem valid_migrations_rejects_zero :
    validMigrations [{ version := 0, name := "zero", statements := ["SELECT 1"] }] = false := by decide

theorem valid_migrations_rejects_overflow_version :
    validMigrations [{ version := 2147483648, name := "huge", statements := ["SELECT 1"] }] = false := by decide

theorem pending_skips_applied (cur : Nat) (ms : List Migration) :
    (pendingMigrations cur ms).all (fun m => m.version > cur) = true := by
  induction ms with
  | nil => rfl
  | cons m rest ih =>
      simp only [pendingMigrations, List.filter] at ih ⊢
      cases h : decide (cur < m.version) <;> simp [h, ih]

structure DbHandle where
  handleId : String
  dbName : String
  deriving Repr, DecidableEq, Inhabited

structure QueryRequest where
  handleId : String
  statement : Statement
  deriving Repr, DecidableEq, Inhabited

structure TransactionRequest where
  handleId : String
  statements : List Statement
  deriving Repr, DecidableEq, Inhabited

structure MigrateRequest where
  handleId : String
  migrations : List Migration
  deriving Repr, DecidableEq, Inhabited

structure QueryResult where
  columns : List String
  rows : List (List SqlValue)
  deriving Repr, DecidableEq, Inhabited

structure ExecResult where
  changes : Nat
  lastInsertRowId : Int
  deriving Repr, DecidableEq, Inhabited

structure MigrateResult where
  previousVersion : Nat
  currentVersion : Nat
  appliedVersions : List Nat
  deriving Repr, DecidableEq, Inhabited

/-! ## Request Encoders & Checked Admission Functions -/

def encodeOpenRequestFor (wv : WireVersion) (req : OpenRequest) : String :=
  let schema := match wv with
    | .v1 => "lakeport.storage.sqlite.open/1"
    | .v2 => "lakeport.storage.sqlite.open/2"
  (Json.mkObj [
    ("schema", .str schema),
    ("dbName", .str req.dbName),
    ("readOnly", .bool req.readOnly),
    ("walMode", .bool req.walMode),
    ("busyTimeoutMs", LakeportJson.toJson req.busyTimeoutMs)
  ]).compress

def encodeOpenRequest (req : OpenRequest) : String :=
  encodeOpenRequestFor .v1 req

/-- Checked V1 open admission (retained for compatibility). -/
def openChecked (cap : Capability) (req : OpenRequest) : Except PluginError String :=
  if !cap.available then
    .error ⟨.unavailable, "SQLite backend unavailable on host"⟩
  else if !req.valid then
    .error ⟨.invalidArgs, "invalid SQLite dbName or busyTimeoutMs"⟩
  else
    .ok (encodeOpenRequest req)

/-- Version-negotiated open admission requiring explicit wire version support on `cap`. -/
def openCheckedFor (wv : WireVersion) (cap : Capability) (req : OpenRequest) :
    Except PluginError String :=
  if !cap.supportsWire wv then
    .error ⟨.unavailable, "SQLite backend unavailable or does not advertise requested wire version"⟩
  else if !req.valid then
    .error ⟨.invalidArgs, "invalid SQLite dbName or busyTimeoutMs"⟩
  else
    .ok (encodeOpenRequestFor wv req)

/-- Checked SQL query request admission and serialization under `wv`. Refuses unnegotiated
capabilities, empty handle/SQL, oversized SQL/params, out-of-bounds integers, and invalid base64
before producing any wire payload. -/
def queryChecked (wv : WireVersion) (cap : Capability) (req : QueryRequest) :
    Except PluginError String := do
  if !cap.supportsWire wv then
    .error ⟨.unavailable, "SQLite backend unavailable or does not advertise requested wire version"⟩
  else if req.handleId.isEmpty then
    .error ⟨.invalidArgs, "missing SQLite handleId"⟩
  else if req.statement.sql.isEmpty || req.statement.sql.utf8ByteSize > 262144 ||
          req.statement.params.length > 256 then
    .error ⟨.invalidArgs, "invalid SQLite statement length or parameter count"⟩
  else
    let encodedParams ← encodeSqlValueListChecked wv req.statement.params
    let schema := match wv with
      | .v1 => "lakeport.storage.sqlite.query/1"
      | .v2 => "lakeport.storage.sqlite.query/2"
    .ok (Json.mkObj [
      ("schema", .str schema),
      ("handleId", .str req.handleId),
      ("sql", .str req.statement.sql),
      ("params", .arr encodedParams.toArray)
    ]).compress

/-- Checked SQL exec request admission and serialization under `wv`. -/
def execChecked (wv : WireVersion) (cap : Capability) (req : QueryRequest) :
    Except PluginError String := do
  if !cap.supportsWire wv then
    .error ⟨.unavailable, "SQLite backend unavailable or does not advertise requested wire version"⟩
  else if req.handleId.isEmpty then
    .error ⟨.invalidArgs, "missing SQLite handleId"⟩
  else if req.statement.sql.isEmpty || req.statement.sql.utf8ByteSize > 262144 ||
          req.statement.params.length > 256 then
    .error ⟨.invalidArgs, "invalid SQLite statement length or parameter count"⟩
  else
    let encodedParams ← encodeSqlValueListChecked wv req.statement.params
    let schema := match wv with
      | .v1 => "lakeport.storage.sqlite.exec/1"
      | .v2 => "lakeport.storage.sqlite.exec/2"
    .ok (Json.mkObj [
      ("schema", .str schema),
      ("handleId", .str req.handleId),
      ("sql", .str req.statement.sql),
      ("params", .arr encodedParams.toArray)
    ]).compress

def encodeStatementListChecked (wv : WireVersion) : List Statement → Except PluginError (List Json)
  | [] => .ok []
  | s :: ss => do
    let j ← Statement.encodeJsonChecked wv s
    let js ← encodeStatementListChecked wv ss
    pure (j :: js)

/-- Checked SQL transaction request admission and serialization under `wv`. Validates EVERY
statement and parameter before producing a payload. -/
def transactionChecked (wv : WireVersion) (cap : Capability) (req : TransactionRequest) :
    Except PluginError String := do
  if !cap.supportsWire wv then
    .error ⟨.unavailable, "SQLite backend unavailable or does not advertise requested wire version"⟩
  else if req.handleId.isEmpty || req.statements.length > 256 then
    .error ⟨.invalidArgs, "invalid SQLite transaction handleId or statement count"⟩
  else
    let encodedStmts ← encodeStatementListChecked wv req.statements
    let schema := match wv with
      | .v1 => "lakeport.storage.sqlite.transaction/1"
      | .v2 => "lakeport.storage.sqlite.transaction/2"
    .ok (Json.mkObj [
      ("schema", .str schema),
      ("handleId", .str req.handleId),
      ("statements", .arr encodedStmts.toArray)
    ]).compress

/-- Checked SQL migration request admission and serialization under `wv`. -/
def migrateChecked (wv : WireVersion) (cap : Capability) (req : MigrateRequest) :
    Except PluginError String :=
  if !cap.supportsWire wv then
    .error ⟨.unavailable, "SQLite backend unavailable or does not advertise requested wire version"⟩
  else if req.handleId.isEmpty || !validMigrations req.migrations then
    .error ⟨.invalidArgs, "invalid SQLite handleId or migration plan"⟩
  else
    let migJson := req.migrations.map fun m =>
      Json.mkObj [
        ("version", LakeportJson.toJson m.version),
        ("name", .str m.name),
        ("statements", LakeportJson.toJson m.statements)
      ]
    let schema := match wv with
      | .v1 => "lakeport.storage.sqlite.migrate/1"
      | .v2 => "lakeport.storage.sqlite.migrate/2"
    .ok (Json.mkObj [
      ("schema", .str schema),
      ("handleId", .str req.handleId),
      ("migrations", .arr migJson.toArray)
    ]).compress

/-! ## Capability-Aware Wire v1 Checked Encoders (Native Int64 Preservation) -/

def Statement.validForV1Domain (dom : V1IntDomain) (s : Statement) : Bool :=
  !s.sql.isEmpty && s.sql.utf8ByteSize ≤ 262144 && s.params.length ≤ 256 &&
  s.params.all (SqlValue.validForV1Domain dom)

def encodeSqlValueListCheckedV1Domain (dom : V1IntDomain) : List SqlValue → Except PluginError (List Json)
  | [] => .ok []
  | v :: vs => do
    let j ← SqlValue.encodeJsonCheckedV1Domain dom v
    let js ← encodeSqlValueListCheckedV1Domain dom vs
    pure (j :: js)

def Statement.encodeJsonCheckedV1Domain (dom : V1IntDomain) (s : Statement) : Except PluginError Json := do
  if s.sql.isEmpty || s.sql.utf8ByteSize > 262144 || s.params.length > 256 then
    .error ⟨.invalidArgs, "invalid SQLite statement length or parameter count"⟩
  else
    let encodedParams ← encodeSqlValueListCheckedV1Domain dom s.params
    .ok (Json.mkObj [
      ("sql", .str s.sql),
      ("params", .arr encodedParams.toArray)
    ])

def encodeStatementListCheckedV1Domain (dom : V1IntDomain) : List Statement → Except PluginError (List Json)
  | [] => .ok []
  | s :: ss => do
    let j ← Statement.encodeJsonCheckedV1Domain dom s
    let js ← encodeStatementListCheckedV1Domain dom ss
    pure (j :: js)

/-- Checked Wire v1 query admission honoring the host's advertised `cap.v1IntDomain` (`.int64` on
native hosts, `.safe53` on Web/legacy/unverified hosts). -/
def queryCheckedV1ForCap (cap : Capability) (req : QueryRequest) : Except PluginError String := do
  if !cap.supportsWire .v1 then
    .error ⟨.unavailable, "SQLite backend unavailable or does not advertise wire v1"⟩
  else if req.handleId.isEmpty then
    .error ⟨.invalidArgs, "missing SQLite handleId"⟩
  else if req.statement.sql.isEmpty || req.statement.sql.utf8ByteSize > 262144 ||
          req.statement.params.length > 256 then
    .error ⟨.invalidArgs, "invalid SQLite statement length or parameter count"⟩
  else
    let encodedParams ← encodeSqlValueListCheckedV1Domain cap.v1IntDomain req.statement.params
    .ok (Json.mkObj [
      ("schema", .str "lakeport.storage.sqlite.query/1"),
      ("handleId", .str req.handleId),
      ("sql", .str req.statement.sql),
      ("params", .arr encodedParams.toArray)
    ]).compress

/-- Checked Wire v1 exec admission honoring `cap.v1IntDomain`. -/
def execCheckedV1ForCap (cap : Capability) (req : QueryRequest) : Except PluginError String := do
  if !cap.supportsWire .v1 then
    .error ⟨.unavailable, "SQLite backend unavailable or does not advertise wire v1"⟩
  else if req.handleId.isEmpty then
    .error ⟨.invalidArgs, "missing SQLite handleId"⟩
  else if req.statement.sql.isEmpty || req.statement.sql.utf8ByteSize > 262144 ||
          req.statement.params.length > 256 then
    .error ⟨.invalidArgs, "invalid SQLite statement length or parameter count"⟩
  else
    let encodedParams ← encodeSqlValueListCheckedV1Domain cap.v1IntDomain req.statement.params
    .ok (Json.mkObj [
      ("schema", .str "lakeport.storage.sqlite.exec/1"),
      ("handleId", .str req.handleId),
      ("sql", .str req.statement.sql),
      ("params", .arr encodedParams.toArray)
    ]).compress

/-- Checked Wire v1 transaction admission honoring `cap.v1IntDomain`. -/
def transactionCheckedV1ForCap (cap : Capability) (req : TransactionRequest) :
    Except PluginError String := do
  if !cap.supportsWire .v1 then
    .error ⟨.unavailable, "SQLite backend unavailable or does not advertise wire v1"⟩
  else if req.handleId.isEmpty || req.statements.length > 256 then
    .error ⟨.invalidArgs, "invalid SQLite transaction handleId or statement count"⟩
  else
    let encodedStmts ← encodeStatementListCheckedV1Domain cap.v1IntDomain req.statements
    .ok (Json.mkObj [
      ("schema", .str "lakeport.storage.sqlite.transaction/1"),
      ("handleId", .str req.handleId),
      ("statements", .arr encodedStmts.toArray)
    ]).compress

/-! ## Fail-Closed Response Decoders -/

/-- Conservative capability decoder: rejects duplicate JSON keys; when `available = false`, forces all
operational feature flags (`walSupported`, `persistent`, `asyncWorker`, `exactInt64`) to `false`,
`v1IntDomain` to `.safe53`, and `supportedWireVersions` to `[]`. When `exactInt64 = false`, version
`2` is excluded from `supportedWireVersions` and `v1IntDomain` is forced to `.safe53`. -/
def decodeCapabilityObj (j : Json) : Option Capability := do
  if !objHasNoDuplicateKeys j then none
  else
  let avail ← (j.getObjValAs? Bool "available").toOption
  let backend := (j.getObjValAs? String "backend").toOption.getD "unknown"
  let ver := (j.getObjValAs? String "sqliteVersion").toOption.getD ""
  let walRaw := (j.getObjValAs? Bool "walSupported").toOption.getD false
  let persRaw := (j.getObjValAs? Bool "persistent").toOption.getD false
  let asyncRaw := (j.getObjValAs? Bool "asyncWorker").toOption.getD false
  let exact64Raw := (j.getObjValAs? Bool "exactInt64").toOption.getD false
  let v1DomRaw :=
    match (j.getObjValAs? String "v1IntegerDomain").toOption with
    | some s => (V1IntDomain.ofString? s).getD .safe53
    | none => .safe53
  let prov := (j.getObjValAs? String "capabilityProvenance").toOption.getD "unverified"
  let unavailReason := (j.getObjValAs? String "unavailabilityReason").toOption.getD ""
  let note := (j.getObjValAs? String "note").toOption.getD ""
  let rawVersions : List Nat :=
    match (j.getObjValAs? (List Nat) "supportedWireVersions").toOption with
    | some vs => vs
    | none => if avail then [1] else []
  if !avail then
    some {
      available := false, backend, sqliteVersion := "",
      walSupported := false, persistent := false, asyncWorker := false,
      exactInt64 := false, v1IntDomain := .safe53, supportedWireVersions := [],
      capabilityProvenance := prov, unavailabilityReason := unavailReason, note
    }
  else
    let pers := persRaw
    let wal := walRaw && pers
    let v1Dom := if exact64Raw then v1DomRaw else .safe53
    let versions :=
      rawVersions.filter (fun v => v == 1 || (v == 2 && exact64Raw))
    some {
      available := true, backend, sqliteVersion := ver,
      walSupported := wal, persistent := pers, asyncWorker := asyncRaw,
      exactInt64 := exact64Raw, v1IntDomain := v1Dom, supportedWireVersions := versions,
      capabilityProvenance := prov, unavailabilityReason := "", note
    }

def decodeCapability (raw : String) : Option Capability := do
  let j ← (Json.parse raw).toOption
  decodeCapabilityObj j

/-- Strict V2 capability decoder requiring explicit `exactInt64`, `supportedWireVersions`, and
`capabilityProvenance` fields. -/
def decodeCapabilityV2Obj (j : Json) : Option Capability := do
  if !objHasNoDuplicateKeys j then none
  else
  let _ ← (j.getObjValAs? Bool "available").toOption
  let _ ← (j.getObjValAs? Bool "exactInt64").toOption
  let _ ← (j.getObjValAs? (List Nat) "supportedWireVersions").toOption
  let _ ← (j.getObjValAs? String "capabilityProvenance").toOption
  decodeCapabilityObj j

def decodeCapabilityV2 (raw : String) : Option Capability := do
  let j ← (Json.parse raw).toOption
  decodeCapabilityV2Obj j

def decodeRowChecked (wv : WireVersion) (ncols : Nat) (cells : List Json) : Option (List SqlValue) :=
  if cells.length != ncols then
    none
  else
    cells.mapM (SqlValue.decodeJsonChecked wv)

def decodeRowCheckedV1Domain (dom : V1IntDomain) (ncols : Nat) (cells : List Json) : Option (List SqlValue) :=
  if cells.length != ncols then
    none
  else
    cells.mapM (SqlValue.decodeJsonCheckedV1Domain dom)

def decodeQueryResultObj (wv : WireVersion) (j : Json) : Option QueryResult := do
  if !objHasNoDuplicateKeys j then none
  else
  let cols ← (j.getObjValAs? (List String) "columns").toOption
  let rawRows ← (j.getObjValAs? (List (List Json)) "rows").toOption
  let rows ← rawRows.mapM (decodeRowChecked wv cols.length)
  some { columns := cols, rows }

def decodeQueryResultObjV1Domain (dom : V1IntDomain) (j : Json) : Option QueryResult := do
  if !objHasNoDuplicateKeys j then none
  else
  let cols ← (j.getObjValAs? (List String) "columns").toOption
  let rawRows ← (j.getObjValAs? (List (List Json)) "rows").toOption
  let rows ← rawRows.mapM (decodeRowCheckedV1Domain dom cols.length)
  some { columns := cols, rows }

/-- Fail-closed query result decoder under `wv`. Rejects duplicate keys, missing `columns`/`rows`,
row width mismatches, unknown value tags, out-of-bounds integers, and invalid base64. -/
def decodeQueryResultFor (wv : WireVersion) (raw : String) : Option QueryResult := do
  let j ← (Json.parse raw).toOption
  decodeQueryResultObj wv j

def decodeQueryResultForCap (wv : WireVersion) (cap : Capability) (raw : String) : Option QueryResult := do
  let j ← (Json.parse raw).toOption
  match wv with
  | .v1 => decodeQueryResultObjV1Domain cap.v1IntDomain j
  | .v2 => decodeQueryResultObj .v2 j

def decodeQueryResult (raw : String) : Option QueryResult :=
  decodeQueryResultFor .v1 raw

def decodeExecResultObj (wv : WireVersion) (j : Json) : Option ExecResult :=
  if !objHasNoDuplicateKeys j then none
  else
  match wv with
  | .v1 => do
    let chN ← match objField? j "changes" with
      | some (.num n) => if n.exponent == 0 && n.mantissa ≥ 0 && isJsSafeInt n.mantissa then some n.mantissa.toNat else none
      | _ => none
    let rid ← match objField? j "lastInsertRowId" with
      | some (.num n) => if n.exponent == 0 && isJsSafeInt n.mantissa then some n.mantissa else none
      | _ => none
    some { changes := chN, lastInsertRowId := rid }
  | .v2 => do
    let chStr ← match objField? j "changes" with | some (.str s) => some s | _ => none
    let ridStr ← match objField? j "lastInsertRowId" with | some (.str s) => some s | _ => none
    let chN ← parseCanonicalNonNegInt64 chStr
    let rid ← parseCanonicalInt64 ridStr
    some { changes := chN, lastInsertRowId := rid }

def decodeExecResultObjV1Domain (dom : V1IntDomain) (j : Json) : Option ExecResult :=
  if !objHasNoDuplicateKeys j then none
  else do
    let chN ← match objField? j "changes" with
      | some (.num n) => if n.exponent == 0 && n.mantissa ≥ 0 && dom.supportsInt n.mantissa then some n.mantissa.toNat else none
      | _ => none
    let rid ← match objField? j "lastInsertRowId" with
      | some (.num n) => if n.exponent == 0 && dom.supportsInt n.mantissa then some n.mantissa else none
      | _ => none
    some { changes := chN, lastInsertRowId := rid }

def decodeExecResultFor (wv : WireVersion) (raw : String) : Option ExecResult := do
  let j ← (Json.parse raw).toOption
  decodeExecResultObj wv j

def decodeExecResultForCap (wv : WireVersion) (cap : Capability) (raw : String) : Option ExecResult := do
  let j ← (Json.parse raw).toOption
  match wv with
  | .v1 => decodeExecResultObjV1Domain cap.v1IntDomain j
  | .v2 => decodeExecResultObj .v2 j

def decodeExecResult (raw : String) : Option ExecResult :=
  decodeExecResultFor .v1 raw

def decodeTransactionResultFor (wv : WireVersion) (raw : String) : Option (List ExecResult) := do
  let j ← (Json.parse raw).toOption
  if !objHasNoDuplicateKeys j then none
  else
  let arr ← (j.getObjValAs? (List Json) "results").toOption
  arr.mapM (decodeExecResultObj wv)

def decodeTransactionResultForCap (wv : WireVersion) (cap : Capability) (raw : String) :
    Option (List ExecResult) := do
  let j ← (Json.parse raw).toOption
  if !objHasNoDuplicateKeys j then none
  else
  let arr ← (j.getObjValAs? (List Json) "results").toOption
  match wv with
  | .v1 => arr.mapM (decodeExecResultObjV1Domain cap.v1IntDomain)
  | .v2 => arr.mapM (decodeExecResultObj .v2)

def decodeMigrateResult (raw : String) : Option MigrateResult := do
  let j ← (Json.parse raw).toOption
  if !objHasNoDuplicateKeys j then none
  else
  let prev ← (j.getObjValAs? Nat "previousVersion").toOption
  let cur ← (j.getObjValAs? Nat "currentVersion").toOption
  let applied ← (j.getObjValAs? (List Nat) "appliedVersions").toOption
  if prev ≤ maxMigrationVersion && cur ≤ maxMigrationVersion && cur ≥ prev &&
     applied.all (fun v => v > prev && v ≤ cur) then
    some { previousVersion := prev, currentVersion := cur, appliedVersions := applied }
  else
    none

/-! ## Checked Effect Invocation Helpers (No Partial Effect Plan on Invalid Input) -/

def openMethodName : WireVersion → String
  | .v1 => "sqlite.open.v1"
  | .v2 => "sqlite.open.v2"

def queryMethodName : WireVersion → String
  | .v1 => "sqlite.query.v1"
  | .v2 => "sqlite.query.v2"

def execMethodName : WireVersion → String
  | .v1 => "sqlite.exec.v1"
  | .v2 => "sqlite.exec.v2"

def transactionMethodName : WireVersion → String
  | .v1 => "sqlite.transaction.v1"
  | .v2 => "sqlite.transaction.v2"

def migrateMethodName : WireVersion → String
  | .v1 => "sqlite.migrate.v1"
  | .v2 => "sqlite.migrate.v2"

def closeMethodName : WireVersion → String
  | .v1 => "sqlite.close.v1"
  | .v2 => "sqlite.close.v2"

/-- Admit and build an `EffectReq` for opening a SQLite handle; returns `.error` with no effect
allocated if `cap` or `req` is rejected. -/
def invokeOpenChecked (wv : WireVersion) (cap : Capability) (g : EffectIdGen) (req : OpenRequest) :
    Except PluginError (EffectReq × EffectIdGen) := do
  let payload ← openCheckedFor wv cap req
  pure (g.pluginInvoke pluginId (openMethodName wv) payload)

/-- Admit and build an `EffectReq` for a SQLite query; returns `.error` with no effect allocated
if `cap`, `handleId`, SQL, or any parameter is invalid for `wv`. -/
def invokeQueryChecked (wv : WireVersion) (cap : Capability) (g : EffectIdGen) (req : QueryRequest) :
    Except PluginError (EffectReq × EffectIdGen) := do
  let payload ← queryChecked wv cap req
  pure (g.pluginInvoke pluginId (queryMethodName wv) payload)

/-- Admit and build an `EffectReq` for a SQLite exec statement; returns `.error` with no effect
allocated if rejected. -/
def invokeExecChecked (wv : WireVersion) (cap : Capability) (g : EffectIdGen) (req : QueryRequest) :
    Except PluginError (EffectReq × EffectIdGen) := do
  let payload ← execChecked wv cap req
  pure (g.pluginInvoke pluginId (execMethodName wv) payload)

/-- Admit and build an `EffectReq` for a SQLite transaction; rejects before effect creation if ANY
statement or parameter is invalid for `wv`. -/
def invokeTransactionChecked (wv : WireVersion) (cap : Capability) (g : EffectIdGen)
    (req : TransactionRequest) : Except PluginError (EffectReq × EffectIdGen) := do
  let payload ← transactionChecked wv cap req
  pure (g.pluginInvoke pluginId (transactionMethodName wv) payload)

/-- Admit and build an `EffectReq` for SQLite migrations; rejects before effect creation if `cap`
or `migrations` is invalid. -/
def invokeMigrateChecked (wv : WireVersion) (cap : Capability) (g : EffectIdGen)
    (req : MigrateRequest) : Except PluginError (EffectReq × EffectIdGen) := do
  let payload ← migrateChecked wv cap req
  pure (g.pluginInvoke pluginId (migrateMethodName wv) payload)

/-! ## Versioned `PluginMethod` Descriptors (V1 Retained + V2 Exact Int64) -/

def capabilitiesMethod : PluginMethod Unit Capability :=
  ⟨pluginId, "sqlite.capabilities.v1", fun _ => "", decodeCapability⟩

def capabilitiesMethodV2 : PluginMethod Unit Capability :=
  ⟨pluginId, "sqlite.capabilities.v2", fun _ => "", decodeCapabilityV2⟩

def openMethod : PluginMethod OpenRequest String :=
  ⟨pluginId, "sqlite.open.v1", encodeOpenRequest,
   fun raw => do
     let j ← (Json.parse raw).toOption
     let hid ← (j.getObjValAs? String "handleId").toOption
     if hid.isEmpty then none else some hid⟩

def openMethodV2 : PluginMethod OpenRequest String :=
  ⟨pluginId, "sqlite.open.v2", encodeOpenRequestFor .v2,
   fun raw => do
     let j ← (Json.parse raw).toOption
     let hid ← (j.getObjValAs? String "handleId").toOption
     if hid.isEmpty then none else some hid⟩

def queryMethod : PluginMethod QueryRequest QueryResult :=
  ⟨pluginId, "sqlite.query.v1",
   fun r => (Json.mkObj [
     ("schema", LakeportJson.toJson "lakeport.storage.sqlite.query/1"),
     ("handleId", LakeportJson.toJson r.handleId),
     ("sql", LakeportJson.toJson r.statement.sql),
     ("params", Json.arr (r.statement.params.map SqlValue.encodeJson).toArray)
   ]).compress,
   decodeQueryResultFor .v1⟩

def queryMethodV2 : PluginMethod QueryRequest QueryResult :=
  ⟨pluginId, "sqlite.query.v2",
   fun r => (Json.mkObj [
     ("schema", LakeportJson.toJson "lakeport.storage.sqlite.query/2"),
     ("handleId", LakeportJson.toJson r.handleId),
     ("sql", LakeportJson.toJson r.statement.sql),
     ("params", Json.arr (r.statement.params.map SqlValue.encodeJsonV2).toArray)
   ]).compress,
   decodeQueryResultFor .v2⟩

def execMethod : PluginMethod QueryRequest ExecResult :=
  ⟨pluginId, "sqlite.exec.v1",
   fun r => (Json.mkObj [
     ("schema", LakeportJson.toJson "lakeport.storage.sqlite.exec/1"),
     ("handleId", LakeportJson.toJson r.handleId),
     ("sql", LakeportJson.toJson r.statement.sql),
     ("params", Json.arr (r.statement.params.map SqlValue.encodeJson).toArray)
   ]).compress,
   decodeExecResultFor .v1⟩

def execMethodV2 : PluginMethod QueryRequest ExecResult :=
  ⟨pluginId, "sqlite.exec.v2",
   fun r => (Json.mkObj [
     ("schema", LakeportJson.toJson "lakeport.storage.sqlite.exec/2"),
     ("handleId", LakeportJson.toJson r.handleId),
     ("sql", LakeportJson.toJson r.statement.sql),
     ("params", Json.arr (r.statement.params.map SqlValue.encodeJsonV2).toArray)
   ]).compress,
   decodeExecResultFor .v2⟩

def transactionMethod : PluginMethod TransactionRequest (List ExecResult) :=
  ⟨pluginId, "sqlite.transaction.v1",
   fun r => (Json.mkObj [
     ("schema", LakeportJson.toJson "lakeport.storage.sqlite.transaction/1"),
     ("handleId", LakeportJson.toJson r.handleId),
     ("statements", Json.arr (r.statements.map Statement.encodeJson).toArray)
   ]).compress,
   decodeTransactionResultFor .v1⟩

def transactionMethodV2 : PluginMethod TransactionRequest (List ExecResult) :=
  ⟨pluginId, "sqlite.transaction.v2",
   fun r => (Json.mkObj [
     ("schema", LakeportJson.toJson "lakeport.storage.sqlite.transaction/2"),
     ("handleId", LakeportJson.toJson r.handleId),
     ("statements", Json.arr (r.statements.map Statement.encodeJsonV2).toArray)
   ]).compress,
   decodeTransactionResultFor .v2⟩

def migrateMethod : PluginMethod MigrateRequest MigrateResult :=
  ⟨pluginId, "sqlite.migrate.v1",
   fun r =>
     let migJson := r.migrations.map fun m =>
       Json.mkObj [
         ("version", LakeportJson.toJson m.version),
         ("name", LakeportJson.toJson m.name),
         ("statements", LakeportJson.toJson m.statements)
       ]
     (Json.mkObj [
       ("schema", LakeportJson.toJson "lakeport.storage.sqlite.migrate/1"),
       ("handleId", LakeportJson.toJson r.handleId),
       ("migrations", Json.arr migJson.toArray)
     ]).compress,
   decodeMigrateResult⟩

def migrateMethodV2 : PluginMethod MigrateRequest MigrateResult :=
  ⟨pluginId, "sqlite.migrate.v2",
   fun r =>
     let migJson := r.migrations.map fun m =>
       Json.mkObj [
         ("version", LakeportJson.toJson m.version),
         ("name", LakeportJson.toJson m.name),
         ("statements", LakeportJson.toJson m.statements)
       ]
     (Json.mkObj [
       ("schema", LakeportJson.toJson "lakeport.storage.sqlite.migrate/2"),
       ("handleId", LakeportJson.toJson r.handleId),
       ("migrations", Json.arr migJson.toArray)
     ]).compress,
   decodeMigrateResult⟩

def closeMethod : PluginMethod String Bool :=
  ⟨pluginId, "sqlite.close.v1",
   fun hid => (Json.mkObj [
     ("schema", LakeportJson.toJson "lakeport.storage.sqlite.close/1"),
     ("handleId", LakeportJson.toJson hid)
   ]).compress,
   fun s => if s == "1" || s == "true" then some true else if s == "0" || s == "false" then some false else none⟩

def closeMethodV2 : PluginMethod String Bool :=
  ⟨pluginId, "sqlite.close.v2",
   fun hid => (Json.mkObj [
     ("schema", LakeportJson.toJson "lakeport.storage.sqlite.close/2"),
     ("handleId", LakeportJson.toJson hid)
   ]).compress,
   fun s => if s == "1" || s == "true" then some true else if s == "0" || s == "false" then some false else none⟩

/-! ## Admission Theorems, Productive Witnesses & Negative Witnesses -/

theorem unnegotiated_open_rejects (req : OpenRequest) :
    openChecked { available := false, backend := "none" } req =
      .error ⟨.unavailable, "SQLite backend unavailable on host"⟩ := rfl

theorem invalid_db_name_rejects (cap : Capability) (h : cap.available = true) :
    openChecked cap { dbName := "../escape.db" } =
      .error ⟨.invalidArgs, "invalid SQLite dbName or busyTimeoutMs"⟩ := by
  have hv : validDbName "../escape.db" = false := by decide
  simp [openChecked, h, OpenRequest.valid, hv]

theorem encodeSqlValueListChecked_requires_all_valid (wv : WireVersion)
    (vs : List SqlValue) (js : List Json)
    (h : encodeSqlValueListChecked wv vs = .ok js) :
    vs.all (SqlValue.validFor wv) = true := by
  induction vs generalizing js with
  | nil => rfl
  | cons v rest ih =>
    simp only [encodeSqlValueListChecked] at h
    cases hv : SqlValue.encodeJsonChecked wv v with
    | error e => rw [hv] at h; cases h
    | ok j =>
      rw [hv] at h
      simp only [bind, Except.bind] at h
      cases hr : encodeSqlValueListChecked wv rest with
      | error e => rw [hr] at h; cases h
      | ok jrest =>
        have hv_ok := SqlValue.encodeJsonChecked_requires_valid wv v j hv
        have hr_ok := ih jrest hr
        simp [hv_ok, hr_ok]

theorem queryChecked_requires_admitted_cap_and_statement (wv : WireVersion) (cap : Capability)
    (req : QueryRequest) (payload : String)
    (h : queryChecked wv cap req = .ok payload) :
    cap.supportsWire wv = true ∧ !req.handleId.isEmpty = true ∧ req.statement.validFor wv = true := by
  unfold queryChecked at h
  split at h
  · cases h
  · rename_i hcap
    have hcap' : cap.supportsWire wv = true := by
      cases hc : cap.supportsWire wv <;> simp [hc] at hcap ⊢
    split at h
    · cases h
    · rename_i hhid
      have hhid' : (!req.handleId.isEmpty) = true := by
        cases hh : req.handleId.isEmpty <;> simp [hh] at hhid ⊢
      split at h
      · cases h
      · rename_i hst
        simp only [bind, Except.bind] at h
        cases hp : encodeSqlValueListChecked wv req.statement.params with
        | error e => rw [hp] at h; cases h
        | ok jps =>
          have hall := encodeSqlValueListChecked_requires_all_valid wv req.statement.params jps hp
          simp only [Bool.or_eq_true, decide_eq_true_eq, not_or] at hst
          have hsql_ne : (!req.statement.sql.isEmpty) = true := by
            cases hs : req.statement.sql.isEmpty <;> simp [hs] at hst ⊢
          have hsql_sz : req.statement.sql.utf8ByteSize ≤ 262144 := by omega
          have hplen : req.statement.params.length ≤ 256 := by omega
          refine ⟨hcap', hhid', ?_⟩
          simp [Statement.validFor, hsql_ne, hsql_sz, hplen, hall]

theorem execChecked_requires_admitted_cap_and_statement (wv : WireVersion) (cap : Capability)
    (req : QueryRequest) (payload : String)
    (h : execChecked wv cap req = .ok payload) :
    cap.supportsWire wv = true ∧ !req.handleId.isEmpty = true ∧ req.statement.validFor wv = true := by
  unfold execChecked at h
  split at h
  · cases h
  · rename_i hcap
    have hcap' : cap.supportsWire wv = true := by
      cases hc : cap.supportsWire wv <;> simp [hc] at hcap ⊢
    split at h
    · cases h
    · rename_i hhid
      have hhid' : (!req.handleId.isEmpty) = true := by
        cases hh : req.handleId.isEmpty <;> simp [hh] at hhid ⊢
      split at h
      · cases h
      · rename_i hst
        simp only [bind, Except.bind] at h
        cases hp : encodeSqlValueListChecked wv req.statement.params with
        | error e => rw [hp] at h; cases h
        | ok jps =>
          have hall := encodeSqlValueListChecked_requires_all_valid wv req.statement.params jps hp
          simp only [Bool.or_eq_true, decide_eq_true_eq, not_or] at hst
          have hsql_ne : (!req.statement.sql.isEmpty) = true := by
            cases hs : req.statement.sql.isEmpty <;> simp [hs] at hst ⊢
          have hsql_sz : req.statement.sql.utf8ByteSize ≤ 262144 := by omega
          have hplen : req.statement.params.length ≤ 256 := by omega
          refine ⟨hcap', hhid', ?_⟩
          simp [Statement.validFor, hsql_ne, hsql_sz, hplen, hall]

theorem encodeStatementListChecked_requires_all_valid (wv : WireVersion)
    (ss : List Statement) (js : List Json)
    (h : encodeStatementListChecked wv ss = .ok js) :
    ss.all (Statement.validFor wv) = true := by
  induction ss generalizing js with
  | nil => rfl
  | cons s rest ih =>
    simp only [encodeStatementListChecked] at h
    cases hs : Statement.encodeJsonChecked wv s with
    | error e => rw [hs] at h; cases h
    | ok j =>
      rw [hs] at h
      simp only [bind, Except.bind] at h
      cases hr : encodeStatementListChecked wv rest with
      | error e => rw [hr] at h; cases h
      | ok jrest =>
        have hrest := ih jrest hr
        unfold Statement.encodeJsonChecked at hs
        split at hs
        · cases hs
        · rename_i hst
          simp only [bind, Except.bind] at hs
          cases hp : encodeSqlValueListChecked wv s.params with
          | error e => rw [hp] at hs; cases hs
          | ok jps =>
            have hall := encodeSqlValueListChecked_requires_all_valid wv s.params jps hp
            simp only [Bool.or_eq_true, decide_eq_true_eq, not_or] at hst
            have hsql_ne : (!s.sql.isEmpty) = true := by
              cases hne : s.sql.isEmpty <;> simp [hne] at hst ⊢
            have hsql_sz : s.sql.utf8ByteSize ≤ 262144 := by omega
            have hplen : s.params.length ≤ 256 := by omega
            have hs_valid : s.validFor wv = true := by
              simp [Statement.validFor, hsql_ne, hsql_sz, hplen, hall]
            simp [hs_valid, hrest]

theorem transactionChecked_requires_admitted_statements (wv : WireVersion) (cap : Capability)
    (req : TransactionRequest) (payload : String)
    (h : transactionChecked wv cap req = .ok payload) :
    cap.supportsWire wv = true ∧ !req.handleId.isEmpty = true ∧
    req.statements.length ≤ 256 ∧ req.statements.all (Statement.validFor wv) = true := by
  unfold transactionChecked at h
  split at h
  · cases h
  · rename_i hcap
    have hcap' : cap.supportsWire wv = true := by
      cases hc : cap.supportsWire wv <;> simp [hc] at hcap ⊢
    split at h
    · cases h
    · rename_i hmeta
      simp only [bind, Except.bind] at h
      cases hs : encodeStatementListChecked wv req.statements with
      | error e => rw [hs] at h; cases h
      | ok js =>
        have hall := encodeStatementListChecked_requires_all_valid wv req.statements js hs
        simp only [Bool.or_eq_true, decide_eq_true_eq, not_or] at hmeta
        have hhid' : (!req.handleId.isEmpty) = true := by
          cases hh : req.handleId.isEmpty <;> simp [hh] at hmeta ⊢
        have hlen : req.statements.length ≤ 256 := by omega
        exact ⟨hcap', hhid', hlen, hall⟩

theorem unnegotiated_v2_query_rejects (cap : Capability) (req : QueryRequest)
    (hno : cap.exactInt64 = false) :
    queryChecked .v2 cap req =
      .error ⟨.unavailable, "SQLite backend unavailable or does not advertise requested wire version"⟩ := by
  simp [queryChecked, Capability.supportsWire, hno]

/-! ### Productive Boundary Witnesses (Prevent Vacuous All-Error Contracts) -/

def sampleV1Capability : Capability := {
  available := true, backend := "wasm-sqlite-memory", sqliteVersion := "3.46.0",
  walSupported := false, persistent := false, asyncWorker := false,
  exactInt64 := false, supportedWireVersions := [1],
  capabilityProvenance := "driver_declared"
}

def sampleV2Capability : Capability := {
  available := true, backend := "LinuxLibSQLite3", sqliteVersion := "3.46.0",
  walSupported := true, persistent := true, asyncWorker := true,
  exactInt64 := true, supportedWireVersions := [1, 2],
  capabilityProvenance := "native_dlopen_verified"
}

theorem witness_v1_accepts_safe_max_and_min :
    (SqlValue.encodeJsonChecked .v1 (.integer 9007199254740991)).isOk = true ∧
    (SqlValue.encodeJsonChecked .v1 (.integer (-9007199254740991))).isOk = true := by
  decide

theorem witness_v2_accepts_2p53_plus_1_and_int64_bounds :
    formatCanonicalInt64? 9007199254740993 = some "9007199254740993" ∧
    formatCanonicalInt64? 9223372036854775807 = some "9223372036854775807" ∧
    formatCanonicalInt64? (-9223372036854775808) = some "-9223372036854775808" ∧
    formatCanonicalInt64? 0 = some "0" := by
  decide

theorem witness_v2_query_and_exec_admitted :
    (queryChecked .v2 sampleV2Capability {
      handleId := "db-1",
      statement := {
        sql := "SELECT ?, ?, ?, ?",
        params := [
          .integer 9007199254740993,
          .integer (-9223372036854775808),
          .integer 9223372036854775807,
          .blob "AQID"
        ]
      }
    }).isOk = true ∧
    (execChecked .v1 sampleV1Capability {
      handleId := "db-1",
      statement := {
        sql := "INSERT INTO t VALUES (?)",
        params := [.integer 9007199254740991]
      }
    }).isOk = true := by
  decide

theorem decodeCapabilityObj_unavailable_sanitizes (j : Json) (cap : Capability)
    (h : decodeCapabilityObj j = some cap) (hno : cap.available = false) :
    cap.walSupported = false ∧ cap.persistent = false ∧ cap.asyncWorker = false ∧
    cap.exactInt64 = false ∧ cap.supportedWireVersions = [] := by
  unfold decodeCapabilityObj at h
  cases hdup : objHasNoDuplicateKeys j with
  | false => simp [hdup] at h
  | true =>
    simp only [hdup, Bool.not_true, Bool.false_eq_true, ↓reduceIte] at h
    cases ha : (j.getObjValAs? Bool "available").toOption with
    | none => simp [ha] at h
    | some avail =>
      cases avail with
      | false =>
        simp [ha] at h
        subst h
        simp
      | true =>
        simp [ha] at h
        subst h
        simp at hno

theorem decodeCapabilityObj_wal_requires_persistent (j : Json) (cap : Capability)
    (h : decodeCapabilityObj j = some cap) (hwal : cap.walSupported = true) :
    cap.persistent = true ∧ cap.available = true := by
  unfold decodeCapabilityObj at h
  cases hdup : objHasNoDuplicateKeys j with
  | false => simp [hdup] at h
  | true =>
    simp only [hdup, Bool.not_true, Bool.false_eq_true, ↓reduceIte] at h
    cases ha : (j.getObjValAs? Bool "available").toOption with
    | none => simp [ha] at h
    | some avail =>
      cases avail with
      | false =>
        simp [ha] at h
        subst h
        simp at hwal
      | true =>
        simp [ha] at h
        subst h
        simp only [Bool.and_eq_true] at hwal
        exact ⟨hwal.2, rfl⟩

theorem decodeCapabilityObj_v1IntDomain_requires_exactInt64 (j : Json) (cap : Capability)
    (h : decodeCapabilityObj j = some cap) (hdom : cap.v1IntDomain = .int64) :
    cap.available = true ∧ cap.exactInt64 = true := by
  unfold decodeCapabilityObj at h
  cases hdup : objHasNoDuplicateKeys j with
  | false => simp [hdup] at h
  | true =>
    simp only [hdup, Bool.not_true, Bool.false_eq_true, ↓reduceIte] at h
    cases ha : (j.getObjValAs? Bool "available").toOption with
    | none => simp [ha] at h
    | some avail =>
      cases avail with
      | false =>
        simp [ha] at h
        subst h
        simp at hdom
      | true =>
        simp [ha] at h
        subst h
        cases hex : (j.getObjValAs? Bool "exactInt64").toOption.getD false with
        | false =>
          simp [hex] at hdom
        | true =>
          exact ⟨rfl, rfl⟩

theorem migrateChecked_requires_admitted_cap_and_valid_migrations (wv : WireVersion)
    (cap : Capability) (req : MigrateRequest) (payload : String)
    (h : migrateChecked wv cap req = .ok payload) :
    cap.supportsWire wv = true ∧ !req.handleId.isEmpty = true ∧ validMigrations req.migrations = true := by
  unfold migrateChecked at h
  split at h
  · cases h
  · rename_i hcap
    have hcap' : cap.supportsWire wv = true := by
      cases hc : cap.supportsWire wv <;> simp [hc] at hcap ⊢
    split at h
    · cases h
    · rename_i hm
      simp only [Bool.or_eq_true, Bool.not_eq_true', not_or] at hm
      have hhid' : (!req.handleId.isEmpty) = true := by
        cases hh : req.handleId.isEmpty <;> simp [hh] at hm ⊢
      have hmig' : validMigrations req.migrations = true := by
        cases hv : validMigrations req.migrations <;> simp [hv] at hm ⊢
      exact ⟨hcap', hhid', hmig'⟩

theorem invokeOpenChecked_requires_admitted (wv : WireVersion) (cap : Capability)
    (g : EffectIdGen) (req : OpenRequest) (res : EffectReq × EffectIdGen)
    (h : invokeOpenChecked wv cap g req = .ok res) :
    cap.supportsWire wv = true ∧ req.valid = true := by
  unfold invokeOpenChecked openCheckedFor at h
  split at h
  · cases h
  · rename_i hcap
    have hcap' : cap.supportsWire wv = true := by
      cases hc : cap.supportsWire wv <;> simp [hc] at hcap ⊢
    split at h
    · cases h
    · rename_i hv
      have hv' : req.valid = true := by
        cases hr : req.valid <;> simp [hr] at hv ⊢
      exact ⟨hcap', hv'⟩

theorem invokeQueryChecked_requires_admitted (wv : WireVersion) (cap : Capability)
    (g : EffectIdGen) (req : QueryRequest) (res : EffectReq × EffectIdGen)
    (h : invokeQueryChecked wv cap g req = .ok res) :
    cap.supportsWire wv = true ∧ !req.handleId.isEmpty = true ∧ req.statement.validFor wv = true := by
  unfold invokeQueryChecked at h
  cases hq : queryChecked wv cap req with
  | error e => rw [hq] at h; cases h
  | ok payload => exact queryChecked_requires_admitted_cap_and_statement wv cap req payload hq

theorem invokeExecChecked_requires_admitted (wv : WireVersion) (cap : Capability)
    (g : EffectIdGen) (req : QueryRequest) (res : EffectReq × EffectIdGen)
    (h : invokeExecChecked wv cap g req = .ok res) :
    cap.supportsWire wv = true ∧ !req.handleId.isEmpty = true ∧ req.statement.validFor wv = true := by
  unfold invokeExecChecked at h
  cases he : execChecked wv cap req with
  | error e => rw [he] at h; cases h
  | ok payload => exact execChecked_requires_admitted_cap_and_statement wv cap req payload he

theorem invokeTransactionChecked_requires_admitted (wv : WireVersion) (cap : Capability)
    (g : EffectIdGen) (req : TransactionRequest) (res : EffectReq × EffectIdGen)
    (h : invokeTransactionChecked wv cap g req = .ok res) :
    cap.supportsWire wv = true ∧ !req.handleId.isEmpty = true ∧
    req.statements.length ≤ 256 ∧ req.statements.all (Statement.validFor wv) = true := by
  unfold invokeTransactionChecked at h
  cases ht : transactionChecked wv cap req with
  | error e => rw [ht] at h; cases h
  | ok payload => exact transactionChecked_requires_admitted_statements wv cap req payload ht

theorem invokeMigrateChecked_requires_admitted (wv : WireVersion) (cap : Capability)
    (g : EffectIdGen) (req : MigrateRequest) (res : EffectReq × EffectIdGen)
    (h : invokeMigrateChecked wv cap g req = .ok res) :
    cap.supportsWire wv = true ∧ !req.handleId.isEmpty = true ∧ validMigrations req.migrations = true := by
  unfold invokeMigrateChecked at h
  cases hm : migrateChecked wv cap req with
  | error e => rw [hm] at h; cases h
  | ok payload => exact migrateChecked_requires_admitted_cap_and_valid_migrations wv cap req payload hm

theorem witness_v2_decode_exact_int64_query_and_exec :
    decodeQueryResultObj .v2 (Json.mkObj [
      ("columns", Json.arr #[.str "a", .str "b", .str "c"]),
      ("rows", Json.arr #[Json.arr #[
        Json.mkObj [("t", .str "int64"), ("v", .str "9007199254740993")],
        Json.mkObj [("t", .str "int64"), ("v", .str "-9223372036854775808")],
        Json.mkObj [("t", .str "int64"), ("v", .str "9223372036854775807")]
      ]])
    ]) =
      some {
        columns := ["a", "b", "c"],
        rows := [[.integer 9007199254740993, .integer (-9223372036854775808), .integer 9223372036854775807]]
      } ∧
    decodeExecResultFor .v2
      "{\"changes\":\"1\",\"lastInsertRowId\":\"9223372036854775807\"}" =
      some { changes := 1, lastInsertRowId := 9223372036854775807 } := by
  decide

theorem witness_v1_decode_safe_query_and_exec :
    decodeQueryResultObj .v1 (Json.mkObj [
      ("columns", Json.arr #[.str "n"]),
      ("rows", Json.arr #[Json.arr #[
        Json.mkObj [("t", .str "int"), ("v", LakeportJson.toJson (9007199254740991 : Int))]
      ]])
    ]) =
      some { columns := ["n"], rows := [[.integer 9007199254740991]] } ∧
    decodeExecResultFor .v1
      "{\"changes\":1,\"lastInsertRowId\":-9007199254740991}" =
      some { changes := 1, lastInsertRowId := -9007199254740991 } := by
  decide

theorem witness_v1_native_int64_domain_roundtrips_and_rejects_overflow :
    (SqlValue.encodeJsonCheckedV1Domain .int64 (.integer 9007199254740993)).isOk = true ∧
    (SqlValue.encodeJsonCheckedV1Domain .int64 (.integer 9223372036854775807)).isOk = true ∧
    (SqlValue.encodeJsonCheckedV1Domain .int64 (.integer (-9223372036854775808))).isOk = true ∧
    (SqlValue.encodeJsonCheckedV1Domain .int64 (.integer 9223372036854775808)).isOk = false ∧
    (SqlValue.encodeJsonCheckedV1Domain .int64 (.integer (-9223372036854775809))).isOk = false ∧
    (SqlValue.encodeJsonCheckedV1Domain .safe53 (.integer 9007199254740992)).isOk = false := by
  decide

/-! ### Negative Witnesses (Precision Loss, Int64 Overflow, Malformed Decimals, Conservative Caps) -/

theorem negative_v1_rejects_2p53_and_2p53_plus_1 :
    (SqlValue.encodeJsonChecked .v1 (.integer 9007199254740992)).isOk = false ∧
    (SqlValue.encodeJsonChecked .v1 (.integer 9007199254740993)).isOk = false ∧
    (SqlValue.encodeJsonChecked .v1 (.integer (-9007199254740992))).isOk = false ∧
    (SqlValue.encodeJsonChecked .v1 (.integer (-9007199254740993))).isOk = false ∧
    decodeQueryResultObj .v1 (Json.mkObj [
      ("columns", Json.arr #[.str "n"]),
      ("rows", Json.arr #[Json.arr #[
        Json.mkObj [("t", .str "int"), ("v", LakeportJson.toJson (9007199254740992 : Int))]
      ]])
    ]) = none ∧
    decodeExecResultFor .v1
      "{\"changes\":1,\"lastInsertRowId\":9007199254740993}" = none := by
  decide

theorem negative_v2_rejects_int64_overflow :
    formatCanonicalInt64? 9223372036854775808 = none ∧
    formatCanonicalInt64? (-9223372036854775809) = none ∧
    parseCanonicalInt64 "9223372036854775808" = none ∧
    parseCanonicalInt64 "-9223372036854775809" = none ∧
    (SqlValue.encodeJsonChecked .v2 (.integer 9223372036854775808)).isOk = false ∧
    (SqlValue.encodeJsonChecked .v2 (.integer (-9223372036854775809))).isOk = false := by
  decide

theorem negative_encodeJsonV2_never_truncates_large_overflow :
    SqlValue.decodeJsonChecked .v2 (SqlValue.encodeJsonV2 (.integer 11000000000000000000)) = none ∧
    SqlValue.decodeJsonChecked .v2 (SqlValue.encodeJsonV2 (.integer (-11000000000000000000))) = none := by
  decide

theorem negative_malformed_canonical_decimals_rejected :
    parseCanonicalInt64 "" = none ∧
    parseCanonicalInt64 "-" = none ∧
    parseCanonicalInt64 "-0" = none ∧
    parseCanonicalInt64 "00" = none ∧
    parseCanonicalInt64 "01" = none ∧
    parseCanonicalInt64 "-01" = none ∧
    parseCanonicalInt64 "+1" = none ∧
    parseCanonicalInt64 " 1" = none ∧
    parseCanonicalInt64 "1 " = none ∧
    parseCanonicalInt64 "1.0" = none ∧
    parseCanonicalInt64 "1e5" = none ∧
    parseCanonicalInt64 "99999999999999999999" = none := by
  decide

theorem negative_tag_and_wire_mismatch_rejected :
    SqlValue.decodeJsonChecked .v2 (Json.mkObj [("t", .str "int"), ("v", LakeportJson.toJson (42 : Int))]) = none ∧
    SqlValue.decodeJsonChecked .v1 (Json.mkObj [("t", .str "int64"), ("v", .str "42")]) = none ∧
    SqlValue.decodeJsonChecked .v2 (Json.mkObj [("t", .str "bogus"), ("v", .str "x")]) = none ∧
    SqlValue.decodeJsonChecked .v2 (Json.mkObj [("t", .str "blob"), ("v", .str "not!base64")]) = none ∧
    (SqlValue.encodeJsonChecked .v2 (.blob "not!base64")).isOk = false := by
  decide

theorem negative_base64_canonical_padding_and_duplicate_keys_rejected :
    isValidBase64 "" = true ∧
    isValidBase64 "AA==" = true ∧
    isValidBase64 "AAA=" = true ∧
    isValidBase64 "AB==" = false ∧
    isValidBase64 "AAB=" = false ∧
    SqlValue.decodeJsonChecked .v2 (Json.mkObj [("t", .str "null"), ("v", LakeportJson.toJson (1 : Int))]) = none ∧
    SqlValue.decodeJsonChecked .v2 (Json.mkObj [("t", .str "int64"), ("v", .str "1"), ("v", .str "2")]) = none ∧
    decodeCapabilityObj (Json.mkObj [("available", .bool true), ("available", .bool false)]) = none := by
  decide

theorem negative_unavailable_capability_forces_false_flags :
    decodeCapabilityObj (Json.mkObj [
      ("available", .bool false),
      ("backend", .str "unavailable"),
      ("walSupported", .bool true),
      ("persistent", .bool true),
      ("asyncWorker", .bool true),
      ("exactInt64", .bool true),
      ("supportedWireVersions", Json.arr #[LakeportJson.toJson (1 : Nat), LakeportJson.toJson (2 : Nat)])
    ]) =
      some {
        available := false, backend := "unavailable", sqliteVersion := "",
        walSupported := false, persistent := false, asyncWorker := false,
        exactInt64 := false, supportedWireVersions := [],
        capabilityProvenance := "unverified", unavailabilityReason := "", note := ""
      } ∧
    decodeCapability "{\"available\":false,\"asyncWorker\":true}" =
      some {
        available := false, backend := "unknown", sqliteVersion := "",
        walSupported := false, persistent := false, asyncWorker := false,
        exactInt64 := false, supportedWireVersions := [],
        capabilityProvenance := "unverified", unavailabilityReason := "", note := ""
      } := by
  decide

theorem negative_transaction_rejects_any_bad_statement :
    (transactionChecked .v1 sampleV1Capability {
      handleId := "db-1",
      statements := [
        { sql := "INSERT INTO t VALUES (?)", params := [.integer 1] },
        { sql := "INSERT INTO t VALUES (?)", params := [.integer 9007199254740993] }
      ]
    }).isOk = false := by
  decide

end LakeportStorage.Sqlite
