/-!
# `LakeportEffects.Types` — Pure Typed Host Effects, Streaming Transport & Native Plugin Model

Typed outbound effect requests (`EffectReq`), inbound host responses (`EffectResp`),
HTTP methods (`HttpMethod`), structured native plugin rejection codes (`PluginErrorCode`),
canonical ASCII-escaped field/header wire packing (`WirePack`), haptic styles (`HapticStyle`),
and monotonic correlation ID allocation (`EffectIdGen`).

Pure Lean 4 `Init` only — no compiler, build-system, or external library imports, and strictly integer/string types.
-/
namespace LakeportEffects

/-- LPDT DataCodec payload module epoch for Lakeport host effects. -/
def moduleEpoch : Nat := 1

/-- Wire2 inbound `named` message ID for host effect responses. -/
def EFFECT_RESPONSE_ID : Nat := 5

/-- Lowercase alias for `EFFECT_RESPONSE_ID` (`named` 5). -/
abbrev effectResponseId : Nat := EFFECT_RESPONSE_ID

/-! ## Haptic Feedback Styles -/

/-- Platform-neutral haptic feedback intensity / notification style. -/
inductive HapticStyle where
  | light
  | medium
  | heavy
  | success
  | warning
  | error
  deriving DecidableEq, Repr, Inhabited

namespace HapticStyle

/-- Canonical wire string representation of a `HapticStyle`. -/
def asString : HapticStyle → String
  | .light => "light"
  | .medium => "medium"
  | .heavy => "heavy"
  | .success => "success"
  | .warning => "warning"
  | .error => "error"

/-- Parse a canonical wire string into a `HapticStyle`. -/
def ofString? : String → Option HapticStyle
  | "light" => some .light
  | "medium" => some .medium
  | "heavy" => some .heavy
  | "success" => some .success
  | "warning" => some .warning
  | "error" => some .error
  | _ => none

/-- Compact numeric tag (`0 .. 5`) for `HapticStyle`. -/
def toTag : HapticStyle → Nat
  | .light => 0
  | .medium => 1
  | .heavy => 2
  | .success => 3
  | .warning => 4
  | .error => 5

/-- Decode a compact numeric tag (`0 .. 5`) into a `HapticStyle`. -/
def ofTag? : Nat → Option HapticStyle
  | 0 => some .light
  | 1 => some .medium
  | 2 => some .heavy
  | 3 => some .success
  | 4 => some .warning
  | 5 => some .error
  | _ => none

theorem ofString_asString (s : HapticStyle) : ofString? s.asString = some s := by
  cases s <;> rfl

theorem asString_ofString {raw : String} {s : HapticStyle} (h : ofString? raw = some s) :
    s.asString = raw := by
  unfold ofString? at h
  split at h <;> simp at h <;> subst h <;> rfl

theorem ofTag_toTag (s : HapticStyle) : ofTag? s.toTag = some s := by
  cases s <;> rfl

theorem toTag_ofTag {n : Nat} {s : HapticStyle} (h : ofTag? n = some s) : s.toTag = n := by
  match n with
  | 0 => cases h; rfl
  | 1 => cases h; rfl
  | 2 => cases h; rfl
  | 3 => cases h; rfl
  | 4 => cases h; rfl
  | 5 => cases h; rfl
  | _ + 6 => cases h

end HapticStyle

/-! ## Standard HTTP Methods -/

/-- Full HTTP request verbs supported by `EffectReq.httpRequest` and `EffectReq.httpStream`. -/
inductive HttpMethod where
  | get
  | post
  | put
  | patch
  | delete
  | head
  | options
  deriving DecidableEq, Repr, Inhabited

namespace HttpMethod

/-- Canonical uppercase HTTP verb string (`"GET"`, `"POST"`, `"PUT"`, `"PATCH"`, `"DELETE"`, `"HEAD"`, `"OPTIONS"`). -/
def asString : HttpMethod → String
  | .get => "GET"
  | .post => "POST"
  | .put => "PUT"
  | .patch => "PATCH"
  | .delete => "DELETE"
  | .head => "HEAD"
  | .options => "OPTIONS"

/-- Parse an uppercase HTTP verb string into an `HttpMethod`. -/
def ofString? : String → Option HttpMethod
  | "GET" => some .get
  | "POST" => some .post
  | "PUT" => some .put
  | "PATCH" => some .patch
  | "DELETE" => some .delete
  | "HEAD" => some .head
  | "OPTIONS" => some .options
  | _ => none

/-- Compact numeric tag (`0 .. 6`) for `HttpMethod`. -/
def toTag : HttpMethod → Nat
  | .get => 0
  | .post => 1
  | .put => 2
  | .patch => 3
  | .delete => 4
  | .head => 5
  | .options => 6

/-- Decode a compact numeric tag (`0 .. 6`) into an `HttpMethod`. -/
def ofTag? : Nat → Option HttpMethod
  | 0 => some .get
  | 1 => some .post
  | 2 => some .put
  | 3 => some .patch
  | 4 => some .delete
  | 5 => some .head
  | 6 => some .options
  | _ => none

theorem ofString_asString (m : HttpMethod) : ofString? m.asString = some m := by
  cases m <;> rfl

theorem asString_ofString {raw : String} {m : HttpMethod} (h : ofString? raw = some m) :
    m.asString = raw := by
  unfold ofString? at h
  split at h <;> simp at h <;> subst h <;> rfl

theorem ofTag_toTag (m : HttpMethod) : ofTag? m.toTag = some m := by
  cases m <;> rfl

theorem toTag_ofTag {n : Nat} {m : HttpMethod} (h : ofTag? n = some m) : m.toTag = n := by
  match n with
  | 0 => cases h; rfl
  | 1 => cases h; rfl
  | 2 => cases h; rfl
  | 3 => cases h; rfl
  | 4 => cases h; rfl
  | 5 => cases h; rfl
  | 6 => cases h; rfl
  | _ + 7 => cases h

end HttpMethod

/-! ## Structured Native Plugin Rejection Codes (Capacitor / Expo Style) -/

/-- Canonical rejection code when a native module (`EffectReq.pluginInvoke` / `pluginSubscribe`)
    fails or is unimplemented on the current host platform. -/
inductive PluginErrorCode where
  | unsupportedPlatform
  | notImplemented
  | permissionDenied
  | invalidArgs
  | unavailable
  | cancelled
  | runtimeError
  deriving DecidableEq, Repr, Inhabited

namespace PluginErrorCode

/-- Canonical uppercase wire code string for a `PluginErrorCode`. -/
def asString : PluginErrorCode → String
  | .unsupportedPlatform => "UNSUPPORTED_PLATFORM"
  | .notImplemented => "NOT_IMPLEMENTED"
  | .permissionDenied => "PERMISSION_DENIED"
  | .invalidArgs => "INVALID_ARGS"
  | .unavailable => "UNAVAILABLE"
  | .cancelled => "CANCELLED"
  | .runtimeError => "RUNTIME_ERROR"

/-- Parse a canonical wire code string into a `PluginErrorCode`. -/
def ofString? : String → Option PluginErrorCode
  | "UNSUPPORTED_PLATFORM" => some .unsupportedPlatform
  | "NOT_IMPLEMENTED" => some .notImplemented
  | "PERMISSION_DENIED" => some .permissionDenied
  | "INVALID_ARGS" => some .invalidArgs
  | "UNAVAILABLE" => some .unavailable
  | "CANCELLED" => some .cancelled
  | "RUNTIME_ERROR" => some .runtimeError
  | _ => none

/-- Compact numeric tag (`0 .. 6`) for `PluginErrorCode`. -/
def toTag : PluginErrorCode → Nat
  | .unsupportedPlatform => 0
  | .notImplemented => 1
  | .permissionDenied => 2
  | .invalidArgs => 3
  | .unavailable => 4
  | .cancelled => 5
  | .runtimeError => 6

/-- Decode a compact numeric tag (`0 .. 6`) into a `PluginErrorCode`. -/
def ofTag? : Nat → Option PluginErrorCode
  | 0 => some .unsupportedPlatform
  | 1 => some .notImplemented
  | 2 => some .permissionDenied
  | 3 => some .invalidArgs
  | 4 => some .unavailable
  | 5 => some .cancelled
  | 6 => some .runtimeError
  | _ => none

theorem ofString_asString (c : PluginErrorCode) : ofString? c.asString = some c := by
  cases c <;> rfl

theorem ofTag_toTag (c : PluginErrorCode) : ofTag? c.toTag = some c := by
  cases c <;> rfl

theorem toTag_ofTag {n : Nat} {c : PluginErrorCode} (h : ofTag? n = some c) : c.toTag = n := by
  match n with
  | 0 => cases h; rfl
  | 1 => cases h; rfl
  | 2 => cases h; rfl
  | 3 => cases h; rfl
  | 4 => cases h; rfl
  | 5 => cases h; rfl
  | 6 => cases h; rfl
  | _ + 7 => cases h

end PluginErrorCode

/-! ## Canonical Bijective ASCII-Escaped Field & Header Wire Packing -/

namespace WirePack

/-- Escape a character list into a `|`-terminated segment:
    `\` → `\\`, `|` → `\p`, any other `c` → `c`, followed by unescaped `|`.
    Because `\` (`0x5C`), `|` (`0x7C`), and `p` (`0x70`) are 7-bit ASCII, the exact same
    state machine operates identically on UTF-8 bytes, UTF-16 units, and Unicode scalars. -/
def escSeg : List Char → List Char
  | [] => ['|']
  | c :: cs =>
    if c = '\\' then '\\' :: '\\' :: escSeg cs
    else if c = '|' then '\\' :: 'p' :: escSeg cs
    else c :: escSeg cs

/-- Fuel-bounded structural inverse of `escSeg`. -/
def unescSegFuel : Nat → List Char → Option (List Char × List Char)
  | 0, _ => none
  | _ + 1, [] => none
  | fuel + 1, c :: rest =>
    if c = '|' then some ([], rest)
    else if c = '\\' then
      match rest with
      | [] => none
      | e :: rest2 =>
        if e = '\\' then
          match unescSegFuel fuel rest2 with
          | some (acc, r) => some ('\\' :: acc, r)
          | none => none
        else if e = 'p' then
          match unescSegFuel fuel rest2 with
          | some (acc, r) => some ('|' :: acc, r)
          | none => none
        else none
    else
      match unescSegFuel fuel rest with
      | some (acc, r) => some (c :: acc, r)
      | none => none


/-- Bounded-stack implementation of segment escaping. -/
def escSegRev : List Char → List Char → List Char
  | [], acc => ('|' :: acc).reverse
  | c :: cs, acc =>
    if c = '\\' then escSegRev cs ('\\' :: '\\' :: acc)
    else if c = '|' then escSegRev cs ('p' :: '\\' :: acc)
    else escSegRev cs (c :: acc)

theorem escSegRev_eq (cs acc : List Char) :
    escSegRev cs acc = acc.reverse ++ escSeg cs := by
  induction cs generalizing acc with
  | nil => simp [escSegRev, escSeg]
  | cons c cs ih =>
    by_cases h : c = '\\'
    · simp [escSegRev, escSeg, h, ih, List.append_assoc]
    · by_cases hp : c = '|'
      · simp [escSegRev, escSeg, hp, ih, List.append_assoc]
      · simp [escSegRev, escSeg, h, hp, ih, List.append_assoc]

/-- Tail-recursive runtime implementation of `escSeg` (proved equal via `escSeg_eq_TR`). -/
def escSegTR (cs : List Char) : List Char := escSegRev cs []
@[csimp] theorem escSeg_eq_TR : escSeg = escSegTR := by
  funext cs
  simp [escSegTR, escSegRev_eq]

/-- Accumulator implementation preserving the inverse's exact fuel semantics. -/
def unescSegRev : Nat → List Char → List Char → Option (List Char × List Char)
  | 0, _, _ => none
  | _ + 1, [], _ => none
  | fuel + 1, c :: rest, acc =>
    if c = '|' then some (acc.reverse, rest)
    else if c = '\\' then
      match rest with
      | [] => none
      | e :: rest2 =>
        if e = '\\' then unescSegRev fuel rest2 ('\\' :: acc)
        else if e = 'p' then unescSegRev fuel rest2 ('|' :: acc)
        else none
    else unescSegRev fuel rest (c :: acc)

theorem unescSegRev_eq (fuel : Nat) (cs acc : List Char) :
    unescSegRev fuel cs acc = (unescSegFuel fuel cs).map
      (fun p => (acc.reverse ++ p.1, p.2)) := by
  induction fuel generalizing cs acc with
  | zero => simp [unescSegRev, unescSegFuel]
  | succ fuel ih =>
    cases cs with
    | nil => simp [unescSegRev, unescSegFuel]
    | cons c rest =>
      by_cases hp : c = '|'
      · simp [unescSegRev, unescSegFuel, hp]
      · by_cases hb : c = '\\'
        · cases rest with
          | nil => simp [unescSegRev, unescSegFuel, hb]
          | cons e rest =>
            by_cases he : e = '\\'
            · simp [unescSegRev, unescSegFuel, hb, he, ih]
              cases unescSegFuel fuel rest <;> simp
            · by_cases hep : e = 'p'
              · simp [unescSegRev, unescSegFuel, hb, hep, ih]
                cases unescSegFuel fuel rest <;> simp
              · simp [unescSegRev, unescSegFuel, hb, he, hep]
        · simp [unescSegRev, unescSegFuel, hp, hb, ih]
          cases unescSegFuel fuel rest <;> simp

/-- Tail-recursive runtime implementation of `unescSegFuel` (proved equal via `unescSegFuel_eq_TR`). -/
def unescSegFuelTR (fuel : Nat) (cs : List Char) := unescSegRev fuel cs []
@[csimp] theorem unescSegFuel_eq_TR : unescSegFuel = unescSegFuelTR := by
  funext fuel cs
  simp [unescSegFuelTR, unescSegRev_eq]

/-- Split off one `|`-terminated escaped segment and return `(decoded, rest)`. -/
def unescSeg (cs : List Char) : Option (List Char × List Char) :=
  unescSegFuel cs.length cs

theorem escSeg_pos (cs : List Char) : 0 < (escSeg cs).length := by
  cases cs with
  | nil => simp [escSeg]
  | cons c tail =>
    by_cases h1 : c = '\\'
    · simp [escSeg, h1]
    · by_cases h2 : c = '|'
      · subst h2
        have hne : ('|' = '\\') ↔ False := by decide
        simp [escSeg, hne]
      · simp [escSeg, h1, h2]

theorem unescSegFuel_escSeg (cs rest : List Char) :
    ∀ (fuel : Nat), (escSeg cs ++ rest).length ≤ fuel →
      unescSegFuel fuel (escSeg cs ++ rest) = some (cs, rest) := by
  induction cs with
  | nil =>
    intro fuel hlen
    cases fuel with
    | zero => simp [escSeg] at hlen
    | succ f => simp [escSeg, unescSegFuel]
  | cons c tail ih =>
    intro fuel hlen
    cases fuel with
    | zero =>
      have hp := escSeg_pos (c :: tail)
      have : 0 < (escSeg (c :: tail) ++ rest).length := by simp [List.length_append]; omega
      omega
    | succ f =>
      by_cases h1 : c = '\\'
      · subst h1
        have hlen' : (escSeg tail ++ rest).length ≤ f := by
          simp [escSeg, List.length_append] at hlen ⊢; omega
        simp [escSeg, unescSegFuel, ih f hlen']
      · by_cases h2 : c = '|'
        · subst h2
          have hne : ('|' = '\\') ↔ False := by decide
          have hlen' : (escSeg tail ++ rest).length ≤ f := by
            simp [escSeg, hne, List.length_append] at hlen ⊢; omega
          simp [escSeg, unescSegFuel, hne, ih f hlen']
        · have hlen' : (escSeg tail ++ rest).length ≤ f := by
            simp [escSeg, h1, h2, List.length_append] at hlen ⊢; omega
          simp [escSeg, unescSegFuel, h1, h2, ih f hlen']

theorem unescSeg_escSeg (cs rest : List Char) :
    unescSeg (escSeg cs ++ rest) = some (cs, rest) :=
  unescSegFuel_escSeg cs rest _ (Nat.le_refl _)

theorem unescSegFuel_spec :
    ∀ (fuel : Nat) (cs acc r : List Char),
      unescSegFuel fuel cs = some (acc, r) →
      escSeg acc ++ r = cs ∧ r.length < cs.length
  | 0, _, _, _, h => by cases h
  | _ + 1, [], _, _, h => by cases h
  | fuel + 1, c :: rest, acc, r, h => by
    simp only [unescSegFuel] at h
    by_cases h1 : c = '|'
    · simp [h1] at h
      rcases h with ⟨rfl, rfl⟩
      subst h1
      exact ⟨rfl, Nat.lt_succ_self _⟩
    · simp only [h1, ↓reduceIte] at h
      by_cases h2 : c = '\\'
      · simp only [h2, ↓reduceIte] at h
        cases rest with
        | nil => cases h
        | cons e rest2 =>
          dsimp only at h
          by_cases he1 : e = '\\'
          · simp only [he1, ↓reduceIte] at h
            cases hu : unescSegFuel fuel rest2 with
            | none => simp [hu] at h
            | some pair =>
              simp [hu] at h
              rcases h with ⟨rfl, rfl⟩
              have ⟨heq, hlt⟩ := unescSegFuel_spec fuel rest2 pair.1 pair.2 hu
              subst h2 he1
              refine ⟨by simp [escSeg, heq], by simp; omega⟩
          · simp only [he1, ↓reduceIte] at h
            by_cases he2 : e = 'p'
            · simp only [he2, ↓reduceIte] at h
              cases hu : unescSegFuel fuel rest2 with
              | none => simp [hu] at h
              | some pair =>
                simp [hu] at h
                rcases h with ⟨rfl, rfl⟩
                have ⟨heq, hlt⟩ := unescSegFuel_spec fuel rest2 pair.1 pair.2 hu
                subst h2 he2
                have hne : ('|' = '\\') ↔ False := by decide
                refine ⟨by simp [escSeg, hne, heq], by simp; omega⟩
            · simp [he2] at h
      · simp only [h2, ↓reduceIte] at h
        cases hu : unescSegFuel fuel rest with
        | none => simp [hu] at h
        | some pair =>
          simp [hu] at h
          rcases h with ⟨rfl, rfl⟩
          have ⟨heq, hlt⟩ := unescSegFuel_spec fuel rest pair.1 pair.2 hu
          refine ⟨by simp [escSeg, h1, h2, heq], by simp; omega⟩

theorem escSeg_unescSeg {cs acc r : List Char} (h : unescSeg cs = some (acc, r)) :
    escSeg acc ++ r = cs :=
  (unescSegFuel_spec cs.length cs acc r h).1

theorem unescSeg_lt {cs acc r : List Char} (h : unescSeg cs = some (acc, r)) :
    r.length < cs.length :=
  (unescSegFuel_spec cs.length cs acc r h).2

/-- Pack two arbitrary strings `(a, b)` into one canonical wire string (`escSeg a ++ b`). -/
def packPair (a b : String) : String :=
  String.ofList (escSeg a.toList ++ b.toList)

/-- Unpack a `packPair`-encoded string into `(a, b)`. -/
def unpackPair (s : String) : Option (String × String) :=
  match unescSeg s.toList with
  | some (aCs, bCs) => some (String.ofList aCs, String.ofList bCs)
  | none => none

theorem unpackPair_packPair (a b : String) :
    unpackPair (packPair a b) = some (a, b) := by
  simp [packPair, unpackPair, unescSeg_escSeg]

theorem packPair_unpackPair {s a b : String} (h : unpackPair s = some (a, b)) :
    packPair a b = s := by
  unfold unpackPair at h
  cases hu : unescSeg s.toList with
  | none => simp [hu] at h
  | some pair =>
    simp [hu] at h
    rcases h with ⟨rfl, rfl⟩
    unfold packPair
    simp [escSeg_unescSeg hu]

/-- Canonical escaped character stream for HTTP headers `[(k, v), ...]`. -/
def encodeHeadersChars : List (String × String) → List Char
  | [] => []
  | (k, v) :: hs => escSeg k.toList ++ (escSeg v.toList ++ encodeHeadersChars hs)

/-- Fuel-bounded decoder for `encodeHeadersChars`. -/
def decodeHeadersFuel : Nat → List Char → Option (List (String × String))
  | _, [] => some []
  | 0, _ :: _ => none
  | fuel + 1, c :: rest =>
    match unescSeg (c :: rest) with
    | none => none
    | some (kCs, r1) =>
      match unescSeg r1 with
      | none => none
      | some (vCs, r2) =>
        match decodeHeadersFuel fuel r2 with
        | none => none
        | some tail => some ((String.ofList kCs, String.ofList vCs) :: tail)

/-- Encode HTTP headers `List (String × String)` into a canonical wire string. -/
def encodeHeaders (hs : List (String × String)) : String :=
  String.ofList (encodeHeadersChars hs)

/-- Decode HTTP headers `List (String × String)` from a canonical wire string. -/
def decodeHeaders (s : String) : Option (List (String × String)) :=
  decodeHeadersFuel s.toList.length s.toList

theorem decodeHeadersFuel_ge :
    ∀ (hs : List (String × String)) (fuel : Nat),
      (encodeHeadersChars hs).length ≤ fuel →
      decodeHeadersFuel fuel (encodeHeadersChars hs) = some hs
  | [], _, _ => by simp [encodeHeadersChars, decodeHeadersFuel]
  | (k, v) :: tail, 0, hlen => by
    have hp := escSeg_pos k.toList
    have : 0 < (encodeHeadersChars ((k, v) :: tail)).length := by
      simp [encodeHeadersChars, List.length_append]; omega
    omega
  | (k, v) :: tail, fuel + 1, hlen => by
    have h1 : unescSeg (encodeHeadersChars ((k, v) :: tail)) =
        some (k.toList, escSeg v.toList ++ encodeHeadersChars tail) := by
      simpa [encodeHeadersChars] using unescSeg_escSeg k.toList (escSeg v.toList ++ encodeHeadersChars tail)
    cases henc : encodeHeadersChars ((k, v) :: tail) with
    | nil =>
      rw [henc] at h1
      cases h1
    | cons c rest =>
      rw [henc] at h1 hlen
      simp only [decodeHeadersFuel, h1, unescSeg_escSeg]
      have hlt1 := unescSeg_lt h1
      have hlt2 := unescSeg_lt (unescSeg_escSeg v.toList (encodeHeadersChars tail))
      have htailFuel : (encodeHeadersChars tail).length ≤ fuel := by
        simp [List.length_append] at hlen hlt1 hlt2
        omega
      simp [decodeHeadersFuel_ge tail fuel htailFuel]

theorem decodeHeaders_encodeHeaders (hs : List (String × String)) :
    decodeHeaders (encodeHeaders hs) = some hs := by
  unfold decodeHeaders encodeHeaders
  rw [String.toList_ofList]
  exact decodeHeadersFuel_ge hs (encodeHeadersChars hs).length (Nat.le_refl _)

theorem encodeHeadersFuel_decode :
    ∀ (fuel : Nat) (cs : List Char) (hs : List (String × String)),
      decodeHeadersFuel fuel cs = some hs →
      encodeHeadersChars hs = cs
  | _, [], hs, h => by
    simp [decodeHeadersFuel] at h
    subst h
    rfl
  | 0, _ :: _, _, h => by simp [decodeHeadersFuel] at h
  | fuel + 1, c :: rest, hs, h => by
    simp only [decodeHeadersFuel] at h
    cases hu1 : unescSeg (c :: rest) with
    | none => simp [hu1] at h
    | some p1 =>
      simp only [hu1] at h
      cases hu2 : unescSeg p1.2 with
      | none => simp [hu2] at h
      | some p2 =>
        simp only [hu2] at h
        cases hd : decodeHeadersFuel fuel p2.2 with
        | none => simp [hd] at h
        | some tail =>
          simp [hd] at h
          subst h
          have htailEq := encodeHeadersFuel_decode fuel p2.2 tail hd
          have hv := escSeg_unescSeg hu2
          have hk := escSeg_unescSeg hu1
          simp [encodeHeadersChars, htailEq, hv, hk]

theorem encodeHeaders_decodeHeaders {s : String} {hs : List (String × String)}
    (h : decodeHeaders s = some hs) :
    encodeHeaders hs = s := by
  unfold decodeHeaders at h
  have heq := encodeHeadersFuel_decode s.toList.length s.toList hs h
  unfold encodeHeaders
  simp [heq]

end WirePack

/-! ## Pure-Init Strict Decimal `Nat` Parser -/

/-- Parse a single ASCII decimal digit character `'0' .. '9'`. -/
def parseAsciiDigit? (c : Char) : Option Nat :=
  let n := c.toNat
  if 48 ≤ n ∧ n < 58 then some (n - 48) else none

theorem parseAsciiDigit?_digitChar {d : Nat} (hd : d < 10) :
    parseAsciiDigit? (Nat.digitChar d) = some d := by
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

/-- Accumulate strict ASCII decimal digits in base 10. -/
def parseDecimalDigitsAcc : List Char → Nat → Option Nat
  | [], acc => some acc
  | c :: cs, acc =>
    match parseAsciiDigit? c with
    | some d => parseDecimalDigitsAcc cs (acc * 10 + d)
    | none => none

/-- Strict pure-`Init` decimal `Nat` parser (rejects empty strings and any non-digit). -/
def parseDecimalNat? (s : String) : Option Nat :=
  match s.toList with
  | [] => none
  | cs => parseDecimalDigitsAcc cs 0

theorem toDigitsCore_ten_ne_nil (fuel n : Nat) (ds : List Char) (h : fuel > 0 ∨ ds ≠ []) :
    Nat.toDigitsCore 10 fuel n ds ≠ [] := by
  induction fuel generalizing n ds with
  | zero =>
    cases h with
    | inl hpos => omega
    | inr hds => simpa [Nat.toDigitsCore] using hds
  | succ f ih =>
    by_cases hdiv : n / 10 = 0
    · simp [Nat.toDigitsCore, hdiv]
    · simp only [Nat.toDigitsCore, hdiv, ↓reduceIte]
      exact ih (n / 10) (Nat.digitChar (n % 10) :: ds) (Or.inr (by simp))

theorem parseDecimalDigitsAcc_toDigitsCore (fuel n : Nat) (ds : List Char) (h : n < fuel) :
    parseDecimalDigitsAcc (Nat.toDigitsCore 10 fuel n ds) 0 =
      parseDecimalDigitsAcc ds n := by
  induction fuel generalizing n ds with
  | zero => omega
  | succ f ih =>
    have hmod : n % 10 < 10 := by omega
    by_cases hdiv : n / 10 = 0
    · have hlt : n < 10 := by omega
      have hn : n % 10 = n := by omega
      simp [Nat.toDigitsCore, hdiv, parseDecimalDigitsAcc, hn, parseAsciiDigit?_digitChar hlt]
    · have hdivLt : n / 10 < f := by omega
      simp only [Nat.toDigitsCore, hdiv, ↓reduceIte]
      rw [ih (n / 10) (Nat.digitChar (n % 10) :: ds) hdivLt]
      have hreconstruct : n / 10 * 10 + n % 10 = n := by omega
      simp [parseDecimalDigitsAcc, parseAsciiDigit?_digitChar hmod, hreconstruct]

theorem parseDecimalNat?_repr (n : Nat) : parseDecimalNat? (Nat.repr n) = some n := by
  change parseDecimalNat? (String.ofList (Nat.toDigits 10 n)) = some n
  unfold parseDecimalNat?
  rw [String.toList_ofList]
  have hne : Nat.toDigits 10 n ≠ [] :=
    toDigitsCore_ten_ne_nil (n + 1) n [] (Or.inl (Nat.succ_pos n))
  cases hcs : Nat.toDigits 10 n with
  | nil => exact absurd hcs hne
  | cons c cs =>
    dsimp only
    rw [← hcs]
    exact parseDecimalDigitsAcc_toDigitsCore (n + 1) n [] (Nat.lt_succ_self n)

/-! ## Outbound Host Effect Requests -/

/-- Typed outbound host effect request emitted by a Lakeport application.
    Encoded under `effectLimits` (1 MiB max LPDT payload, depth 32, nat bytes 16) and bounded per
    step by `StyledApp.profile` (`Session2.Profile` `BatchBounds`). -/
inductive EffectReq where
  /-- HTTP GET request to `url`; host replies with `EffectResp.httpResult reqId status body`. -/
  | httpGet (reqId : Nat) (url : String)
  /-- HTTP POST request to `url` with UTF-8 text `body`; host replies with `EffectResp.httpResult reqId status body`. -/
  | httpPost (reqId : Nat) (url : String) (body : String)
  /-- Read a value by `key` from persistent host key-value storage; host replies with `EffectResp.kvValue`. -/
  | kvGet (reqId : Nat) (key : String)
  /-- Store UTF-8 `value` under `key` in persistent host key-value storage; host replies with `EffectResp.kvAck`. -/
  | kvSet (reqId : Nat) (key : String) (value : String)
  /-- Delete `key` from persistent host key-value storage; host replies with `EffectResp.kvAck`. -/
  | kvDelete (reqId : Nat) (key : String)
  /-- One-shot host timer delaying `ms` milliseconds; host replies with `EffectResp.timerFired reqId`. -/
  | sleepMs (reqId : Nat) (ms : Nat)
  /-- Request writing UTF-8 `text` to the host clipboard; host replies with `EffectResp.clipboardAck`. -/
  | clipboardWrite (reqId : Nat) (text : String)
  /-- Request haptic feedback with `style`; host replies with `EffectResp.hapticAck`. -/
  | haptic (reqId : Nat) (style : HapticStyle)
  /-- Open a WebSocket to `url` with optional subprotocol `protocol` (`connId = reqId`); host replies with `wsOpened` or `wsClosed`. -/
  | wsConnect (reqId : Nat) (url : String) (protocol : String)
  /-- Send a UTF-8 text WebSocket frame on `connId`; host replies with `EffectResp.wsSent reqId connId`. -/
  | wsSend (reqId : Nat) (connId : Nat) (payload : String)
  /-- Close WebSocket `connId` with close `reason`; host replies with `EffectResp.wsClosed`. -/
  | wsClose (reqId : Nat) (connId : Nat) (reason : String)
  /-- HTTP request with a supported verb, headers, and a text body.
      A base64 string is sent literally; this constructor does not decode binary bodies. -/
  | httpRequest (reqId : Nat) (method : HttpMethod) (url : String) (headers : List (String × String)) (body : String)
  /-- Streaming HTTP / Server-Sent Events (`SSE` / chunked `ReadableStream`) request. -/
  | httpStream (reqId : Nat) (method : HttpMethod) (url : String) (headers : List (String × String)) (body : String)
  /-- Abort an in-flight `httpGet`, `httpPost`, `httpRequest`, or `httpStream` (`AbortController`). -/
  | httpCancel (reqId : Nat) (targetReqId : Nat)
  /-- Binary WebSocket frame (`base64`-encoded payload, RFC 6455 opcode `0x2`). -/
  | wsSendBytes (reqId : Nat) (connId : Nat) (base64 : String)
  /-- Invoke a wrapped native module method (Capacitor / Expo Modules / TurboModule RPC). -/
  | pluginInvoke (reqId : Nat) (pluginId : String) (method : String) (payload : String)
  /-- Subscribe to streaming native module / native view events (`subId = reqId`). -/
  | pluginSubscribe (reqId : Nat) (pluginId : String) (event : String) (payload : String)
  /-- Cancel an active `pluginSubscribe` listener (`subId`). -/
  | pluginUnsubscribe (reqId : Nat) (subId : Nat)
  deriving DecidableEq, Repr, Inhabited

namespace EffectReq

/-- Correlation request ID carried by an `EffectReq`. -/
def reqId : EffectReq → Nat
  | .httpGet id _ => id
  | .httpPost id _ _ => id
  | .kvGet id _ => id
  | .kvSet id _ _ => id
  | .kvDelete id _ => id
  | .sleepMs id _ => id
  | .clipboardWrite id _ => id
  | .haptic id _ => id
  | .wsConnect id _ _ => id
  | .wsSend id _ _ => id
  | .wsClose id _ _ => id
  | .httpRequest id _ _ _ _ => id
  | .httpStream id _ _ _ _ => id
  | .httpCancel id _ => id
  | .wsSendBytes id _ _ => id
  | .pluginInvoke id _ _ _ => id
  | .pluginSubscribe id _ _ _ => id
  | .pluginUnsubscribe id _ => id

/-- Wire operation tag (`1 .. 18`) of an `EffectReq`. -/
def opTag : EffectReq → Nat
  | .httpGet _ _ => 1
  | .httpPost _ _ _ => 2
  | .kvGet _ _ => 3
  | .kvSet _ _ _ => 4
  | .kvDelete _ _ => 5
  | .sleepMs _ _ => 6
  | .clipboardWrite _ _ => 7
  | .haptic _ _ => 8
  | .wsConnect _ _ _ => 9
  | .wsSend _ _ _ => 10
  | .wsClose _ _ _ => 11
  | .httpRequest _ _ _ _ _ => 12
  | .httpStream _ _ _ _ _ => 13
  | .httpCancel _ _ => 14
  | .wsSendBytes _ _ _ => 15
  | .pluginInvoke _ _ _ _ => 16
  | .pluginSubscribe _ _ _ _ => 17
  | .pluginUnsubscribe _ _ => 18

/-- Convert an `EffectReq` to its outbound wire tuple `(opTag, reqId, arg1, arg2)`. -/
def toWireTuple : EffectReq → Nat × Nat × String × String
  | .httpGet id url => (1, id, url, "")
  | .httpPost id url body => (2, id, url, body)
  | .kvGet id key => (3, id, key, "")
  | .kvSet id key value => (4, id, key, value)
  | .kvDelete id key => (5, id, key, "")
  | .sleepMs id ms => (6, id, Nat.repr ms, "")
  | .clipboardWrite id text => (7, id, text, "")
  | .haptic id style => (8, id, style.asString, "")
  | .wsConnect id url protocol => (9, id, url, protocol)
  | .wsSend id connId payload => (10, id, Nat.repr connId, payload)
  | .wsClose id connId reason => (11, id, Nat.repr connId, reason)
  | .httpRequest id method url headers body =>
    (12, id, WirePack.packPair method.asString url, WirePack.packPair (WirePack.encodeHeaders headers) body)
  | .httpStream id method url headers body =>
    (13, id, WirePack.packPair method.asString url, WirePack.packPair (WirePack.encodeHeaders headers) body)
  | .httpCancel id targetReqId => (14, id, Nat.repr targetReqId, "")
  | .wsSendBytes id connId base64 => (15, id, Nat.repr connId, base64)
  | .pluginInvoke id pluginId method payload =>
    (16, id, WirePack.packPair pluginId method, payload)
  | .pluginSubscribe id pluginId event payload =>
    (17, id, WirePack.packPair pluginId event, payload)
  | .pluginUnsubscribe id subId => (18, id, Nat.repr subId, "")

/-- Parse a wire tuple `(opTag, reqId, arg1, arg2)` into a typed `EffectReq`. -/
def ofWireTuple? : (Nat × Nat × String × String) → Option EffectReq
  | (1, id, url, arg2) =>
    if arg2 = "" then some (.httpGet id url) else none
  | (2, id, url, body) =>
    some (.httpPost id url body)
  | (3, id, key, arg2) =>
    if arg2 = "" then some (.kvGet id key) else none
  | (4, id, key, value) =>
    some (.kvSet id key value)
  | (5, id, key, arg2) =>
    if arg2 = "" then some (.kvDelete id key) else none
  | (6, id, msStr, arg2) =>
    if arg2 = "" then (parseDecimalNat? msStr).map (.sleepMs id) else none
  | (7, id, text, arg2) =>
    if arg2 = "" then some (.clipboardWrite id text) else none
  | (8, id, styleStr, arg2) =>
    if arg2 = "" then (HapticStyle.ofString? styleStr).map (.haptic id) else none
  | (9, id, url, protocol) =>
    some (.wsConnect id url protocol)
  | (10, id, connStr, payload) =>
    (parseDecimalNat? connStr).map (fun cid => .wsSend id cid payload)
  | (11, id, connStr, reason) =>
    (parseDecimalNat? connStr).map (fun cid => .wsClose id cid reason)
  | (12, id, arg1, arg2) =>
    match WirePack.unpackPair arg1, WirePack.unpackPair arg2 with
    | some (mStr, url), some (hsStr, body) =>
      match HttpMethod.ofString? mStr, WirePack.decodeHeaders hsStr with
      | some m, some hs => some (.httpRequest id m url hs body)
      | _, _ => none
    | _, _ => none
  | (13, id, arg1, arg2) =>
    match WirePack.unpackPair arg1, WirePack.unpackPair arg2 with
    | some (mStr, url), some (hsStr, body) =>
      match HttpMethod.ofString? mStr, WirePack.decodeHeaders hsStr with
      | some m, some hs => some (.httpStream id m url hs body)
      | _, _ => none
    | _, _ => none
  | (14, id, targetStr, arg2) =>
    if arg2 = "" then (parseDecimalNat? targetStr).map (.httpCancel id) else none
  | (15, id, connStr, base64) =>
    (parseDecimalNat? connStr).map (fun cid => .wsSendBytes id cid base64)
  | (16, id, arg1, payload) =>
    match WirePack.unpackPair arg1 with
    | some (pluginId, method) => some (.pluginInvoke id pluginId method payload)
    | none => none
  | (17, id, arg1, payload) =>
    match WirePack.unpackPair arg1 with
    | some (pluginId, event) => some (.pluginSubscribe id pluginId event payload)
    | none => none
  | (18, id, subStr, arg2) =>
    if arg2 = "" then (parseDecimalNat? subStr).map (.pluginUnsubscribe id) else none
  | _ => none

end EffectReq

/-! ## Inbound Host Effect Responses -/

/-- Platform API refusal. Success receipts attest API acceptance only, not physical effects. -/
inductive EffectError where
  | unavailable | denied | resource | failed
  deriving DecidableEq, Repr, Inhabited

namespace EffectError
/-- Wire numeric error code (`1 = unavailable`, `2 = denied`, `3 = resource`, `4 = failed`). -/
def toTag : EffectError → Nat
  | .unavailable => 1 | .denied => 2 | .resource => 3 | .failed => 4
end EffectError

private instance [DecidableEq ε] [DecidableEq α] : DecidableEq (Except ε α) := fun a b => by
  cases a with
  | error e => cases b with
    | error f => exact if h : e = f then isTrue (h ▸ rfl) else isFalse (by intro h'; exact h (Except.error.inj h'))
    | ok v => exact isFalse (by intro h; cases h)
  | ok v => cases b with
    | error e => exact isFalse (by intro h; cases h)
    | ok w => exact if h : v = w then isTrue (h ▸ rfl) else isFalse (by intro h'; exact h (Except.ok.inj h'))

/-- Typed inbound host effect response delivered via `named` message `EFFECT_RESPONSE_ID` (`5`). -/
inductive EffectResp where
  /-- Response to `EffectReq.httpGet` or `httpPost` with HTTP `status` (`0` on transport failure) and response `body`. -/
  | httpResult (reqId : Nat) (status : Nat) (body : String)
  /-- Response to `EffectReq.kvGet`: `.ok (some val)` if found, `.ok none` if absent, or `.error err`. -/
  | kvValue (reqId : Nat) (result : Except EffectError (Option String))
  /-- Response to `EffectReq.kvSet` or `kvDelete` for `key`. -/
  | kvAck (reqId : Nat) (key : String) (result : Except EffectError Unit)
  /-- Delivery notification that `EffectReq.sleepMs reqId ms` elapsed. -/
  | timerFired (reqId : Nat)
  /-- Response to `EffectReq.clipboardWrite`. -/
  | clipboardAck (reqId : Nat) (result : Except EffectError Unit)
  /-- Response to `EffectReq.haptic`. -/
  | hapticAck (reqId : Nat) (result : Except EffectError Unit)
  /-- WebSocket connection `connId` opened with negotiated `protocol`. -/
  | wsOpened (connId : Nat) (protocol : String)
  /-- Inbound UTF-8 text WebSocket frame on `connId` with monotonic `seq`. -/
  | wsMessage (connId : Nat) (seq : Nat) (payload : String)
  /-- Host accepted `EffectReq.wsSend` / `wsSendBytes` `reqId` for transmission on `connId`. -/
  | wsSent (reqId : Nat) (connId : Nat)
  /-- WebSocket `connId` closed with RFC 6455 close `code` and `reason`. -/
  | wsClosed (connId : Nat) (code : Nat) (reason : String)
  /-- Full HTTP response carrying status code, response headers, and body. -/
  | httpResponse (reqId : Nat) (status : Nat) (headers : List (String × String)) (body : String)
  /-- Incremental chunk or SSE event frame from an `httpStream` request. -/
  | httpStreamChunk (reqId : Nat) (seq : Nat) (chunk : String)
  /-- Terminal completion of an `httpStream` (`error = ""` on clean EOF). -/
  | httpStreamEnd (reqId : Nat) (status : Nat) (error : String)
  /-- Acknowledgement that `targetReqId` was cancelled (`httpCancel`). -/
  | httpCancelled (reqId : Nat) (targetReqId : Nat)
  /-- Inbound binary WebSocket frame (`base64`-encoded bytes, monotonic `seq`). -/
  | wsBinary (connId : Nat) (seq : Nat) (base64 : String)
  /-- Successful resolution of a `pluginInvoke` call (`payload` JSON/wire string). -/
  | pluginResult (reqId : Nat) (payload : String)
  /-- Structured rejection of a `pluginInvoke` or `pluginSubscribe` call (e.g. `.unsupportedPlatform`). -/
  | pluginError (reqId : Nat) (code : PluginErrorCode) (message : String)
  /-- Streaming event emitted by an active `pluginSubscribe` listener or wrapped native view. -/
  | pluginEvent (subId : Nat) (seq : Nat) (payload : String)
  deriving DecidableEq, Repr, Inhabited

namespace EffectResp

/-- Correlation request / connection / subscription ID matched by an `EffectResp`. -/
def reqId : EffectResp → Nat
  | .httpResult id _ _ => id
  | .kvValue id _ => id
  | .kvAck id _ _ => id
  | .timerFired id => id
  | .clipboardAck id _ => id
  | .hapticAck id _ => id
  | .wsOpened id _ => id
  | .wsMessage id _ _ => id
  | .wsSent id _ => id
  | .wsClosed id _ _ => id
  | .httpResponse id _ _ _ => id
  | .httpStreamChunk id _ _ => id
  | .httpStreamEnd id _ _ => id
  | .httpCancelled id _ => id
  | .wsBinary id _ _ => id
  | .pluginResult id _ => id
  | .pluginError id _ _ => id
  | .pluginEvent id _ _ => id

/-- Wire response kind tag (`1 .. 18`) of an `EffectResp`. -/
def opTag : EffectResp → Nat
  | .httpResult _ _ _ => 1
  | .kvValue _ _ => 2
  | .kvAck _ _ _ => 3
  | .timerFired _ => 4
  | .clipboardAck _ _ => 5
  | .hapticAck _ _ => 6
  | .wsOpened _ _ => 7
  | .wsMessage _ _ _ => 8
  | .wsSent _ _ => 9
  | .wsClosed _ _ _ => 10
  | .httpResponse _ _ _ _ => 11
  | .httpStreamChunk _ _ _ => 12
  | .httpStreamEnd _ _ _ => 13
  | .httpCancelled _ _ => 14
  | .wsBinary _ _ _ => 15
  | .pluginResult _ _ => 16
  | .pluginError _ _ _ => 17
  | .pluginEvent _ _ _ => 18

/-- Encode an `EffectResp` into its inbound wire tuple `(kindTag, reqId, statusOrFound, payload)`. -/
def toTuple : EffectResp → Nat × Nat × Nat × String
  | .httpResult id status body => (1, id, status, body)
  | .kvValue id (.ok none) => (2, id, 0, "")
  | .kvValue id (.ok (some value)) => (2, id, 1, value)
  | .kvValue id (.error e) => (2, id, e.toTag + 1, "")
  | .kvAck id key (.ok ()) => (3, id, 0, key)
  | .kvAck id key (.error e) => (3, id, e.toTag, key)
  | .timerFired id => (4, id, 0, "")
  | .clipboardAck id (.ok ()) => (5, id, 0, "")
  | .clipboardAck id (.error e) => (5, id, e.toTag, "")
  | .hapticAck id (.ok ()) => (6, id, 0, "")
  | .hapticAck id (.error e) => (6, id, e.toTag, "")
  | .wsOpened connId protocol => (7, connId, 101, protocol)
  | .wsMessage connId seq payload => (8, connId, seq, payload)
  | .wsSent id connId => (9, id, connId, "")
  | .wsClosed connId code reason => (10, connId, code, reason)
  | .httpResponse id status headers body =>
    (11, id, status, WirePack.packPair (WirePack.encodeHeaders headers) body)
  | .httpStreamChunk id seq chunk => (12, id, seq, chunk)
  | .httpStreamEnd id status error => (13, id, status, error)
  | .httpCancelled id targetReqId => (14, id, targetReqId, "")
  | .wsBinary connId seq base64 => (15, connId, seq, base64)
  | .pluginResult id payload => (16, id, 0, payload)
  | .pluginError id code message => (17, id, code.toTag, message)
  | .pluginEvent subId seq payload => (18, subId, seq, payload)

/-- Decode an inbound wire tuple `(kindTag, reqId, statusOrFound, payload)` into `EffectResp`. -/
def ofTuple? : (Nat × Nat × Nat × String) → Option EffectResp
  | (1, id, status, body) => some (.httpResult id status body)
  | (2, id, 0, payload) => if payload = "" then some (.kvValue id (.ok none)) else none
  | (2, id, 1, payload) => some (.kvValue id (.ok (some payload)))
  | (2, id, 2, payload) => if payload = "" then some (.kvValue id (.error .unavailable)) else none
  | (2, id, 3, payload) => if payload = "" then some (.kvValue id (.error .denied)) else none
  | (2, id, 4, payload) => if payload = "" then some (.kvValue id (.error .resource)) else none
  | (2, id, 5, payload) => if payload = "" then some (.kvValue id (.error .failed)) else none
  | (3, id, 0, payload) => some (.kvAck id payload (.ok ()))
  | (3, id, 1, payload) => some (.kvAck id payload (.error .unavailable))
  | (3, id, 2, payload) => some (.kvAck id payload (.error .denied))
  | (3, id, 3, payload) => some (.kvAck id payload (.error .resource))
  | (3, id, 4, payload) => some (.kvAck id payload (.error .failed))
  | (4, id, 0, payload) => if payload = "" then some (.timerFired id) else none
  | (5, id, 0, payload) => if payload = "" then some (.clipboardAck id (.ok ())) else none
  | (5, id, 1, payload) => if payload = "" then some (.clipboardAck id (.error .unavailable)) else none
  | (5, id, 2, payload) => if payload = "" then some (.clipboardAck id (.error .denied)) else none
  | (5, id, 3, payload) => if payload = "" then some (.clipboardAck id (.error .resource)) else none
  | (5, id, 4, payload) => if payload = "" then some (.clipboardAck id (.error .failed)) else none
  | (6, id, 0, payload) => if payload = "" then some (.hapticAck id (.ok ())) else none
  | (6, id, 1, payload) => if payload = "" then some (.hapticAck id (.error .unavailable)) else none
  | (6, id, 2, payload) => if payload = "" then some (.hapticAck id (.error .denied)) else none
  | (6, id, 3, payload) => if payload = "" then some (.hapticAck id (.error .resource)) else none
  | (6, id, 4, payload) => if payload = "" then some (.hapticAck id (.error .failed)) else none
  | (7, connId, 101, protocol) => some (.wsOpened connId protocol)
  | (8, connId, seq, payload) => some (.wsMessage connId seq payload)
  | (9, id, connId, payload) => if payload = "" then some (.wsSent id connId) else none
  | (10, connId, code, reason) => some (.wsClosed connId code reason)
  | (11, id, status, payload) =>
    match WirePack.unpackPair payload with
    | some (hsStr, body) =>
      match WirePack.decodeHeaders hsStr with
      | some hs => some (.httpResponse id status hs body)
      | none => none
    | none => none
  | (12, id, seq, chunk) => some (.httpStreamChunk id seq chunk)
  | (13, id, status, error) => some (.httpStreamEnd id status error)
  | (14, id, targetReqId, payload) => if payload = "" then some (.httpCancelled id targetReqId) else none
  | (15, connId, seq, base64) => some (.wsBinary connId seq base64)
  | (16, id, 0, payload) => some (.pluginResult id payload)
  | (17, id, codeTag, message) =>
    (PluginErrorCode.ofTag? codeTag).map (fun c => .pluginError id c message)
  | (18, subId, seq, payload) => some (.pluginEvent subId seq payload)
  | _ => none

end EffectResp

/-! ## Monotonic Correlation ID Generator -/

/-- Pure monotonic request ID generator for correlating `EffectReq` and `EffectResp`. -/
structure EffectIdGen where
  nextId : Nat := 1
  deriving DecidableEq, Repr, Inhabited

namespace EffectIdGen

/-- Fresh generator starting at `nextId = 1`. -/
def init : EffectIdGen := { nextId := 1 }

/-- Allocate a fresh request ID and advance `nextId` by `1`. -/
def alloc (g : EffectIdGen) : Nat × EffectIdGen :=
  (g.nextId, { nextId := g.nextId + 1 })

/-- Allocate `EffectReq.httpGet` with a fresh request ID. -/
def httpGet (g : EffectIdGen) (url : String) : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.httpGet id url, g')

/-- Allocate `EffectReq.httpPost` with a fresh request ID. -/
def httpPost (g : EffectIdGen) (url : String) (body : String) : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.httpPost id url body, g')

/-- Allocate `EffectReq.kvGet` with a fresh request ID. -/
def kvGet (g : EffectIdGen) (key : String) : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.kvGet id key, g')

/-- Allocate `EffectReq.kvSet` with a fresh request ID. -/
def kvSet (g : EffectIdGen) (key : String) (value : String) : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.kvSet id key value, g')

/-- Allocate `EffectReq.kvDelete` with a fresh request ID. -/
def kvDelete (g : EffectIdGen) (key : String) : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.kvDelete id key, g')

/-- Allocate `EffectReq.sleepMs` with a fresh request ID. -/
def sleepMs (g : EffectIdGen) (ms : Nat) : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.sleepMs id ms, g')

/-- Allocate `EffectReq.clipboardWrite` with a fresh request ID. -/
def clipboardWrite (g : EffectIdGen) (text : String) : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.clipboardWrite id text, g')

/-- Allocate `EffectReq.haptic` with a fresh request ID. -/
def haptic (g : EffectIdGen) (style : HapticStyle) : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.haptic id style, g')

/-- Allocate `EffectReq.wsConnect` with a fresh request/connection ID (`connId = reqId`). -/
def wsConnect (g : EffectIdGen) (url : String) (protocol : String := "") : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.wsConnect id url protocol, g')

/-- Allocate `EffectReq.wsSend` on `connId` with a fresh correlation request ID. -/
def wsSend (g : EffectIdGen) (connId : Nat) (payload : String) : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.wsSend id connId payload, g')

/-- Allocate `EffectReq.wsClose` on `connId` with a fresh correlation request ID. -/
def wsClose (g : EffectIdGen) (connId : Nat) (reason : String := "") : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.wsClose id connId reason, g')

/-- Allocate `EffectReq.httpRequest` with a fresh request ID. -/
def httpRequest (g : EffectIdGen) (method : HttpMethod) (url : String)
    (headers : List (String × String) := []) (body : String := "") : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.httpRequest id method url headers body, g')

/-- Allocate `EffectReq.httpStream` (SSE / chunked streaming HTTP) with a fresh request ID. -/
def httpStream (g : EffectIdGen) (method : HttpMethod) (url : String)
    (headers : List (String × String) := []) (body : String := "") : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.httpStream id method url headers body, g')

/-- Allocate `EffectReq.httpCancel` targeting `targetReqId` with a fresh request ID. -/
def httpCancel (g : EffectIdGen) (targetReqId : Nat) : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.httpCancel id targetReqId, g')

/-- Allocate `EffectReq.wsSendBytes` on `connId` with a fresh correlation request ID. -/
def wsSendBytes (g : EffectIdGen) (connId : Nat) (base64 : String) : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.wsSendBytes id connId base64, g')

/-- Allocate `EffectReq.pluginInvoke` for a native module call with a fresh correlation request ID. -/
def pluginInvoke (g : EffectIdGen) (pluginId : String) (method : String) (payload : String := "{}") :
    EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.pluginInvoke id pluginId method payload, g')

/-- Allocate `EffectReq.pluginSubscribe` (`subId = reqId`) with a fresh subscription ID. -/
def pluginSubscribe (g : EffectIdGen) (pluginId : String) (event : String) (payload : String := "{}") :
    EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.pluginSubscribe id pluginId event payload, g')

/-- Allocate `EffectReq.pluginUnsubscribe` for `subId` with a fresh correlation request ID. -/
def pluginUnsubscribe (g : EffectIdGen) (subId : Nat) : EffectReq × EffectIdGen :=
  let (id, g') := g.alloc
  (.pluginUnsubscribe id subId, g')

end EffectIdGen

end LakeportEffects
