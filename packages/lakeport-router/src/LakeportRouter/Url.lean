/-!
# `LakeportRouter.Url` — segment URL parsing, formatting, and verified codecs

Pure `List Char` path helpers and kernel-verified `Nat` / `UrlCodec` primitives.
-/
namespace LakeportRouter

/-- Strip a leading `'#'` when `raw` is a hash-route of the form `"#/..."`. -/
def stripHashRoute (raw : String) : String :=
  match raw.toList with
  | '#' :: '/' :: rest => String.ofList ('/' :: rest)
  | _ => raw

/-- Keep characters before any `'?'` query or `'#'` fragment. -/
def dropQueryAndHash (s : String) : String :=
  String.ofList (s.toList.takeWhile (fun c => c != '?' && c != '#'))

/-- Split a `List Char` on `'/'`, dropping empty segments and reversing accumulated chunks. -/
def splitSlashAux : List Char → List Char → List (List Char)
  | [], [] => []
  | [], cur => [cur.reverse]
  | '/' :: cs, [] => splitSlashAux cs []
  | '/' :: cs, cur => cur.reverse :: splitSlashAux cs []
  | c :: cs, cur => splitSlashAux cs (c :: cur)

/-- Parse a raw URL or path into non-empty path segments (handling `"/..."` and `"#/..."`). -/
def parsePathSegments (raw : String) : List String :=
  let cleaned := dropQueryAndHash (stripHashRoute raw)
  (splitSlashAux cleaned.toList []).map String.ofList

/-- Format path segments as a canonical `"/"`-prefixed URL path. -/
def formatSegments (segs : List String) : String :=
  "/" ++ "/".intercalate segs

/-! ## Verified decimal `Nat` segment codec -/

/-- ASCII digit character `'0' .. '9'` for `d < 10`. -/
def digitChar (d : Nat) : Char :=
  Char.ofNat (48 + d)

/-- Parse a single ASCII digit character `'0' .. '9'`. -/
def charDigit? (c : Char) : Option Nat :=
  let n := c.toNat
  if 48 ≤ n ∧ n < 58 then some (n - 48) else none

theorem charDigit?_digitChar {d : Nat} (hd : d < 10) : charDigit? (digitChar d) = some d := by
  match d, hd with
  | 0, _ => rfl
  | 1, _ => rfl
  | 2, _ => rfl
  | 3, _ => rfl
  | 4, _ => rfl
  | 5, _ => rfl
  | 6, _ => rfl
  | 7, _ => rfl
  | 8, _ => rfl
  | 9, _ => rfl
  | _ + 10, hd => omega

/-- Decimal digit list of `n` (always non-empty; `0` encodes as `['0']`). -/
def natToDigitsPos (n : Nat) : List Char :=
  if n < 10 then
    [digitChar n]
  else
    natToDigitsPos (n / 10) ++ [digitChar (n % 10)]
termination_by n
decreasing_by omega

/-- Tail-recursive helper accumulating trailing digits onto `acc`. -/
def natToDigitsAux (n : Nat) (acc : List Char) : List Char :=
  if n < 10 then
    digitChar n :: acc
  else
    natToDigitsAux (n / 10) (digitChar (n % 10) :: acc)
termination_by n
decreasing_by omega

/-- Parse decimal digits with base-10 accumulator `acc`. -/
def parseDigitsAcc : List Char → Nat → Option Nat
  | [], acc => some acc
  | c :: cs, acc =>
    match charDigit? c with
    | some d => parseDigitsAcc cs (acc * 10 + d)
    | none => none

/-- Encode `n` as a decimal URL segment string. -/
def encodeNatSeg (n : Nat) : String :=
  String.ofList (natToDigitsPos n)

/-- Decode a non-empty decimal URL segment string into a `Nat`. -/
def decodeNatSeg (s : String) : Option Nat :=
  match s.toList with
  | [] => none
  | cs => parseDigitsAcc cs 0

theorem natToDigitsPos_ne_nil (n : Nat) : natToDigitsPos n ≠ [] := by
  rw [natToDigitsPos]
  split <;> simp

theorem parseDigitsAcc_append (cs₁ cs₂ : List Char) (acc : Nat) :
    parseDigitsAcc (cs₁ ++ cs₂) acc =
      match parseDigitsAcc cs₁ acc with
      | some a => parseDigitsAcc cs₂ a
      | none => none := by
  induction cs₁ generalizing acc with
  | nil => rfl
  | cons c cs ih =>
    simp only [List.cons_append, parseDigitsAcc]
    cases charDigit? c with
    | none => rfl
    | some d => exact ih (acc * 10 + d)

theorem parseDigitsAcc_natToDigitsPos (n : Nat) :
    parseDigitsAcc (natToDigitsPos n) 0 = some n := by
  induction n using Nat.strongRecOn with
  | ind n ih =>
    rw [natToDigitsPos]
    split
    · rename_i hlt
      rw [parseDigitsAcc, charDigit?_digitChar hlt]
      simp [parseDigitsAcc]
    · rename_i hge
      have ihDiv : parseDigitsAcc (natToDigitsPos (n / 10)) 0 = some (n / 10) :=
        ih (n / 10) (by omega)
      have hmod : n % 10 < 10 := by omega
      rw [parseDigitsAcc_append, ihDiv]
      dsimp only
      rw [parseDigitsAcc, charDigit?_digitChar hmod]
      dsimp only [parseDigitsAcc]
      congr 1
      omega

theorem decodeNatSeg_encodeNatSeg (n : Nat) : decodeNatSeg (encodeNatSeg n) = some n := by
  unfold decodeNatSeg encodeNatSeg
  rw [String.toList_ofList]
  cases h : natToDigitsPos n with
  | nil => exact absurd h (natToDigitsPos_ne_nil n)
  | cons c cs =>
    dsimp only
    rw [← h]
    exact parseDigitsAcc_natToDigitsPos n

/-! ## Typed URL codecs and round-trip law -/

/-- Bidirectional segment codec for a typed route sum/inductive. -/
structure UrlCodec (Route : Type) where
  toSegments : Route → List String
  ofSegments : List String → Option Route

/-- Proof obligation that `ofSegments` is a left inverse to `toSegments`. -/
class LawfulUrlCodec {Route : Type} (c : UrlCodec Route) : Prop where
  ofSegments_toSegments : ∀ r : Route, c.ofSegments (c.toSegments r) = some r

/-- Canonical `"/"`-prefixed URL string for route `r`. -/
def UrlCodec.formatPath {Route : Type} (c : UrlCodec Route) (r : Route) : String :=
  formatSegments (c.toSegments r)

/-- A typed path with opaque, undecoded URL suffixes. -/
structure Location (Route : Type) where
  route : Route
  query : Option String := none
  fragment : Option String := none
  deriving DecidableEq, Inhabited

/-- Split only the first delimiter, preserving a present-empty component. -/
def splitComponent (delimiter : Char) (raw : String) : String × Option String :=
  let cs := raw.toList
  (String.ofList (cs.takeWhile (· != delimiter)),
   match cs.dropWhile (· != delimiter) with
   | [] => none
   | _ :: rest => some (String.ofList rest))

/-- Query is delimited before the fragment; a question mark inside a fragment is opaque. -/
def urlSuffixes (raw : String) : Option String × Option String :=
  let (beforeHash, fragment) := splitComponent '#' (stripHashRoute raw)
  ((splitComponent '?' beforeHash).2, fragment)

/-- Parse a path or hash route, retaining every suffix byte without decoding. -/
def UrlCodec.parseUrl {Route : Type} (c : UrlCodec Route) (raw : String) : Option (Location Route) :=
  (c.ofSegments (parsePathSegments raw)).map fun route =>
    { route, query := (urlSuffixes raw).1, fragment := (urlSuffixes raw).2 }

/-- Explicit domain projection for applications and existing route-only proofs. -/
theorem UrlCodec.parseUrl_route {Route : Type} (c : UrlCodec Route) (raw : String) :
    (c.parseUrl raw).map (·.route) = c.ofSegments (parsePathSegments raw) := by
  unfold parseUrl
  cases c.ofSegments (parsePathSegments raw) <;> rfl

/-- Format an optional URL suffix (such as query `"?"` or fragment `"#"`) when present. -/
def formatSuffix (delimiter : String) : Option String → String
  | none => ""
  | some value => delimiter ++ value

/-- Canonical path spelling, with suffix presence and contents preserved. -/
def UrlCodec.formatUrl {Route : Type} (c : UrlCodec Route) (l : Location Route) : String :=
  c.formatPath l.route ++ formatSuffix "?" l.query ++ formatSuffix "#" l.fragment

/-- Path round trip and raw component boundaries are explicit domain obligations.
In particular a query must not contain a literal '#'; percent escapes stay opaque. -/
theorem UrlCodec.parseUrl_formatUrl {Route : Type} (c : UrlCodec Route) [LawfulUrlCodec c]
    (l : Location Route)
    (path : parsePathSegments (c.formatUrl l) = c.toSegments l.route)
    (suffixes : urlSuffixes (c.formatUrl l) = (l.query, l.fragment)) :
    c.parseUrl (c.formatUrl l) = some l := by
  simp only [parseUrl, path, LawfulUrlCodec.ofSegments_toSegments, Option.map_some, suffixes]

theorem UrlCodec.parseUrl_suffixes {Route : Type} (c : UrlCodec Route) (raw : String)
    (l : Location Route) (h : c.parseUrl raw = some l) :
    (l.query, l.fragment) = urlSuffixes raw := by
  unfold parseUrl at h
  cases hr : c.ofSegments (parsePathSegments raw) with
  | none => simp only [hr, Option.map_none] at h; contradiction
  | some r =>
    simp only [hr, Option.map_some, Option.some.injEq] at h
    rw [← h]

end LakeportRouter
