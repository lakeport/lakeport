import Std.Data.HashMap

/-!
# `CompareOracles` — Lean 4.35 Multi-Engine CSS Layout & Reftest Comparator (report v2)

Native host tool (zero Python, zero `sorry`). Geometry uses exact integer millipixel arithmetic
(`1000` millipixels = `1.000px`); no `Float` rounding enters any verdict.

Engines: `chromium`, `android`, `apple` are **required**; `windows` is optional. Each engine
result file is discovered in `--oracle-dir` as `<engine>-results.json` (preferred) or the alias
`oracle-<engine>.json`, unless an explicit `--<engine> PATH` is given.

- **3-engine mode** (no Windows file): pairs `chromium_vs_android`, `chromium_vs_apple`,
  `android_vs_apple`.
- **4-engine mode** (Windows file present): additionally `chromium_vs_windows`,
  `android_vs_windows`, `apple_vs_windows` (6 pairs).

Per-case pair status is one of `match`, `mismatch`, `missing_in_<engine>`, `missing_in_both`,
`incomplete_nodes`. The overall verdict is `pass` only when every required engine is loaded,
covers every suite case and node, all pairs match within 1.000px, and every engine matches all
internal reference-equality pairs exactly (0 millipixels). Missing coverage yields `incomplete`;
any disagreement yields `fail`; an input marked `"synthetic": true` can never yield `pass`
(`not_evidence`). Exit code: 0 pass, 1 fail, 2 incomplete / not_evidence, 3 usage or I/O error.

A comparator verdict is a statement about measured result files only — it is not a proof that
any runtime conforms beyond the cases and engines actually measured.
-/

inductive JVal where
  | jNull
  | jBool (b : Bool)
  | jMilli (m : Int) (raw : String)
  | jStr (s : String)
  | jArr (xs : List JVal)
  | jObj (kvs : List (String × JVal))
  deriving Inhabited

/-! ## Exact Decimal -> Millipixel (`Int`) Parser (Zero `Float`) -/

def digitVal? (c : Char) : Option Int :=
  let n := c.toNat
  if 48 ≤ n && n < 58 then some (Int.ofNat (n - 48)) else none

def parseUintChars : List Char → Int → Option Int
  | [], acc => some acc
  | c :: cs, acc =>
    match digitVal? c with
    | some d => parseUintChars cs (acc * 10 + d)
    | none => none

/-- Parse up to 3 fractional digits (with half-up rounding on the 4th digit) into `0..1000`. -/
def parseFracMilli : List Char → Option Int
  | [] => some 0
  | [d1] => do
    let v1 ← digitVal? d1
    pure (v1 * 100)
  | [d1, d2] => do
    let v1 ← digitVal? d1
    let v2 ← digitVal? d2
    pure (v1 * 100 + v2 * 10)
  | d1 :: d2 :: d3 :: rest => do
    let v1 ← digitVal? d1
    let v2 ← digitVal? d2
    let v3 ← digitVal? d3
    let base := v1 * 100 + v2 * 10 + v3
    match rest with
    | [] => pure base
    | d4 :: tail => do
      let v4 ← digitVal? d4
      let _ ← parseUintChars tail 0
      pure (if v4 ≥ 5 then base + 1 else base)

def pow10Nat : Nat → Int
  | 0 => 1
  | n + 1 => 10 * pow10Nat n

def trimStr (raw : String) : String :=
  let dropWs := fun (cs : List Char) => cs.dropWhile (fun c => c == ' ' || c == '\n' || c == '\r' || c == '\t')
  String.ofList (dropWs (dropWs raw.toList).reverse).reverse

/-- Parse JSON numeric literal into exact integer millipixels (`1.0` -> `1000`). -/
partial def parseDecimalToMilli (raw : String) : Option Int := do
  let s := trimStr raw
  if s.isEmpty then none else
  let cs := s.toList
  let (neg, body) :=
    match cs with
    | '-' :: r => (true, r)
    | '+' :: r => (false, r)
    | r => (false, r)
  -- Split optional scientific exponent `e` / `E`
  let bodyStr := String.ofList body
  let expParts := (bodyStr.splitOn "e").flatMap (fun part => part.splitOn "E")
  match expParts with
  | [mantissa] =>
    let dotParts := mantissa.splitOn "."
    let mag ←
      match dotParts with
      | [intPart] =>
        if intPart.isEmpty then none
        else do
          let iv ← parseUintChars intPart.toList 0
          pure (iv * 1000)
      | [intPart, fracPart] => do
        let iv ← if intPart.isEmpty then some 0 else parseUintChars intPart.toList 0
        let fv ← parseFracMilli fracPart.toList
        pure (iv * 1000 + fv)
      | _ => none
    pure (if neg then -mag else mag)
  | [mantissa, expStr] =>
    let (expNeg, expChars) :=
      match expStr.toList with
      | '-' :: r => (true, r)
      | '+' :: r => (false, r)
      | r => (false, r)
    let expVal ← parseUintChars expChars 0
    let baseMilli ← parseDecimalToMilli mantissa
    let expNat := expVal.toNat
    let scaled :=
      if expNeg then baseMilli / pow10Nat expNat
      else baseMilli * pow10Nat expNat
    pure (if neg then -scaled else scaled)
  | _ => none

/-! ## Fast Linear-Index JSON Parser over `Array Char` -/

def isWs (c : Char) : Bool :=
  c == ' ' || c == '\n' || c == '\r' || c == '\t'

partial def skipWs (a : Array Char) (i : Nat) : Nat :=
  if h : i < a.size then
    if isWs a[i] then skipWs a (i + 1) else i
  else i

def hexVal? (c : Char) : Option Nat :=
  let n := c.toNat
  if 48 ≤ n && n < 58 then some (n - 48)
  else if 65 ≤ n && n ≤ 70 then some (10 + n - 65)
  else if 97 ≤ n && n ≤ 102 then some (10 + n - 97)
  else none

partial def parseStringBody (a : Array Char) (i : Nat) (acc : List Char) : Except String (String × Nat) :=
  if h : i < a.size then
    let c := a[i]
    if c == '"' then
      .ok (String.ofList acc.reverse, i + 1)
    else if c == '\\' then
      if h2 : i + 1 < a.size then
        let esc := a[i + 1]
        match esc with
        | '"' => parseStringBody a (i + 2) ('"' :: acc)
        | '\\' => parseStringBody a (i + 2) ('\\' :: acc)
        | '/' => parseStringBody a (i + 2) ('/' :: acc)
        | 'b' => parseStringBody a (i + 2) ('\x08' :: acc)
        | 'f' => parseStringBody a (i + 2) ('\x0c' :: acc)
        | 'n' => parseStringBody a (i + 2) ('\n' :: acc)
        | 'r' => parseStringBody a (i + 2) ('\r' :: acc)
        | 't' => parseStringBody a (i + 2) ('\t' :: acc)
        | 'u' =>
          if h6 : i + 5 < a.size then
            match hexVal? a[i + 2], hexVal? a[i + 3], hexVal? a[i + 4], hexVal? a[i + 5] with
            | some d1, some d2, some d3, some d4 =>
              let code := ((d1 * 16 + d2) * 16 + d3) * 16 + d4
              parseStringBody a (i + 6) (Char.ofNat code :: acc)
            | _, _, _, _ => .error s!"bad \\u escape at {i}"
          else .error s!"truncated \\u escape at {i}"
        | other => parseStringBody a (i + 2) (other :: acc)
      else .error s!"unterminated escape at {i}"
    else
      parseStringBody a (i + 1) (c :: acc)
  else .error "unterminated JSON string"

def isNumChar (c : Char) : Bool :=
  let n := c.toNat
  (48 ≤ n && n < 58) || c == '-' || c == '+' || c == '.' || c == 'e' || c == 'E'

partial def takeNumChars (a : Array Char) (i : Nat) (acc : List Char) : List Char × Nat :=
  if h : i < a.size then
    if isNumChar a[i] then takeNumChars a (i + 1) (a[i] :: acc)
    else (acc.reverse, i)
  else (acc.reverse, i)

def matchLit (a : Array Char) (i : Nat) (lit : List Char) : Option Nat :=
  match lit with
  | [] => some i
  | c :: cs =>
    if h : i < a.size then
      if a[i] == c then matchLit a (i + 1) cs else none
    else none

mutual
partial def parseJVal (a : Array Char) (i0 : Nat) : Except String (JVal × Nat) := do
  let i := skipWs a i0
  if h : i < a.size then
    let c := a[i]
    if c == '"' then
      let (s, j) ← parseStringBody a (i + 1) []
      pure (.jStr s, j)
    else if c == '{' then
      let j := skipWs a (i + 1)
      if h2 : j < a.size then
        if a[j] == '}' then pure (.jObj [], j + 1)
        else parseJObj a j []
      else .error "unterminated JSON object"
    else if c == '[' then
      let j := skipWs a (i + 1)
      if h2 : j < a.size then
        if a[j] == ']' then pure (.jArr [], j + 1)
        else parseJArr a j []
      else .error "unterminated JSON array"
    else if c == 't' then
      match matchLit a i ['t', 'r', 'u', 'e'] with
      | some j => pure (.jBool true, j)
      | none => .error s!"expected true at {i}"
    else if c == 'f' then
      match matchLit a i ['f', 'a', 'l', 's', 'e'] with
      | some j => pure (.jBool false, j)
      | none => .error s!"expected false at {i}"
    else if c == 'n' then
      match matchLit a i ['n', 'u', 'l', 'l'] with
      | some j => pure (.jNull, j)
      | none => .error s!"expected null at {i}"
    else if c == '-' || (48 ≤ c.toNat && c.toNat < 58) then
      let (ncs, j) := takeNumChars a i []
      let raw := String.ofList ncs
      match parseDecimalToMilli raw with
      | some m => pure (.jMilli m raw, j)
      | none => .error s!"invalid JSON number '{raw}' at {i}"
    else
      .error s!"unexpected character '{c}' at {i}"
  else
    .error "unexpected EOF in JSON"

partial def parseJArr (a : Array Char) (i0 : Nat) (acc : List JVal) : Except String (JVal × Nat) := do
  let (v, i1) ← parseJVal a i0
  let i2 := skipWs a i1
  if h : i2 < a.size then
    if a[i2] == ',' then parseJArr a (i2 + 1) (v :: acc)
    else if a[i2] == ']' then pure (.jArr (v :: acc).reverse, i2 + 1)
    else .error s!"expected ',' or ']' in array at {i2}"
  else .error "unterminated array"

partial def parseJObj (a : Array Char) (i0 : Nat) (acc : List (String × JVal)) : Except String (JVal × Nat) := do
  let i := skipWs a i0
  if h : i < a.size then
    if a[i] != '"' then .error s!"expected string key at {i}" else
    let (k, i1) ← parseStringBody a (i + 1) []
    let i2 := skipWs a i1
    if h2 : i2 < a.size then
      if a[i2] != ':' then .error s!"expected ':' after key '{k}' at {i2}" else
      let (v, i3) ← parseJVal a (i2 + 1)
      let i4 := skipWs a i3
      if h4 : i4 < a.size then
        if a[i4] == ',' then parseJObj a (i4 + 1) ((k, v) :: acc)
        else if a[i4] == '}' then pure (.jObj ((k, v) :: acc).reverse, i4 + 1)
        else .error s!"expected ',' or '}' after field '{k}' at {i4}"
      else .error "unterminated object"
    else .error "expected ':' before EOF"
  else .error "unexpected EOF in object"
end

def parseJson (text : String) : Except String JVal := do
  let arr := text.toList.toArray
  let (v, j) ← parseJVal arr 0
  let endPos := skipWs arr j
  if endPos != arr.size then
    .error s!"trailing characters at {endPos}"
  else
    pure v


/-! ## JSON Query & Millipixel Box Helpers -/

def JVal.field? (v : JVal) (k : String) : Option JVal :=
  match v with
  | .jObj kvs => (kvs.find? fun p => p.1 == k).map Prod.snd
  | _ => none

def JVal.asStr? : JVal → Option String
  | .jStr s => some s
  | _ => none

def JVal.asBool? : JVal → Option Bool
  | .jBool b => some b
  | _ => none

def JVal.asMilli? : JVal → Option Int
  | .jMilli m _ => some m
  | .jStr s => parseDecimalToMilli s
  | _ => none

def JVal.asArr? : JVal → Option (List JVal)
  | .jArr xs => some xs
  | _ => none

def JVal.asObj? : JVal → Option (List (String × JVal))
  | .jObj kvs => some kvs
  | _ => none

structure MilliRect where
  x : Int
  y : Int
  w : Int
  h : Int
  deriving Inhabited

def intAbs (x : Int) : Int := if x < 0 then -x else x
def intMax (a b : Int) : Int := if a ≥ b then a else b

def rectDelta (a b : MilliRect) : Int × Int × Int × Int × Int :=
  let dx := intAbs (a.x - b.x)
  let dy := intAbs (a.y - b.y)
  let dw := intAbs (a.w - b.w)
  let dh := intAbs (a.h - b.h)
  (dx, dy, dw, dh, intMax (intMax dx dy) (intMax dw dh))

def padMilli3 (n : Nat) : String :=
  if n < 10 then s!"00{n}" else if n < 100 then s!"0{n}" else s!"{n}"

/-- Format millipixel `Int` as decimal pixel string (`1250` -> `"1.250"`). -/
def formatMilliPx (m : Int) : String :=
  let a := (intAbs m).toNat
  (if m < 0 then "-" else "") ++ s!"{a / 1000}.{padMilli3 (a % 1000)}"

def decodeRect? (v : JVal) : Option MilliRect := do
  let x ← (v.field? "x").orElse (fun _ => v.field? "left") >>= JVal.asMilli?
  let y ← (v.field? "y").orElse (fun _ => v.field? "top") >>= JVal.asMilli?
  let w ← (v.field? "w").orElse (fun _ => v.field? "width") >>= JVal.asMilli?
  let h ← (v.field? "h").orElse (fun _ => v.field? "height") >>= JVal.asMilli?
  pure { x, y, w, h }

def decodeCaseNodes (v : JVal) : Std.HashMap String MilliRect :=
  let tableVal := (v.field? "nodes").getD v
  match tableVal.asObj? with
  | none => {}
  | some kvs =>
    kvs.foldl (init := {}) fun m (nid, nv) =>
      match decodeRect? nv with
      | some r => m.insert nid r
      | none => m

/-! ## SHA-256 (FIPS 180-4) for suite/result provenance binding -/

def sha256K : Array UInt32 := #[
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2]

def rotr32 (x n : UInt32) : UInt32 := (x >>> n) ||| (x <<< (32 - n))

def hex8 (x : UInt32) : String :=
  let ds := Nat.toDigits 16 x.toNat
  String.ofList (List.replicate (8 - ds.length) '0' ++ ds)

def sha256Hex (msg : ByteArray) : String := Id.run do
  let bitLen : UInt64 := msg.size.toUInt64 * 8
  let mut buf := msg.push 0x80
  while buf.size % 64 != 56 do
    buf := buf.push 0
  for k in [0:8] do
    buf := buf.push ((bitLen >>> (UInt64.ofNat (8 * (7 - k)))) &&& 0xff).toUInt8
  let mut hs : Array UInt32 := #[0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                                 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
  let nBlocks := buf.size / 64
  for blk in [0:nBlocks] do
    let base := blk * 64
    let mut w : Array UInt32 := Array.replicate 64 0
    for t in [0:16] do
      let o := base + 4 * t
      w := w.set! t ((buf[o]!.toUInt32 <<< 24) ||| (buf[o + 1]!.toUInt32 <<< 16) |||
                     (buf[o + 2]!.toUInt32 <<< 8) ||| buf[o + 3]!.toUInt32)
    for t in [16:64] do
      let x15 := w[t - 15]!
      let x2 := w[t - 2]!
      let s0 := rotr32 x15 7 ^^^ rotr32 x15 18 ^^^ (x15 >>> 3)
      let s1 := rotr32 x2 17 ^^^ rotr32 x2 19 ^^^ (x2 >>> 10)
      w := w.set! t (w[t - 16]! + s0 + w[t - 7]! + s1)
    let mut a := hs[0]!
    let mut b := hs[1]!
    let mut c := hs[2]!
    let mut d := hs[3]!
    let mut e := hs[4]!
    let mut f := hs[5]!
    let mut g := hs[6]!
    let mut h := hs[7]!
    for t in [0:64] do
      let S1 := rotr32 e 6 ^^^ rotr32 e 11 ^^^ rotr32 e 25
      let ch := (e &&& f) ^^^ ((~~~ e) &&& g)
      let t1 := h + S1 + ch + sha256K[t]! + w[t]!
      let S0 := rotr32 a 2 ^^^ rotr32 a 13 ^^^ rotr32 a 22
      let maj := (a &&& b) ^^^ (a &&& c) ^^^ (b &&& c)
      let t2 := S0 + maj
      h := g
      g := f
      f := e
      e := d + t1
      d := c
      c := b
      b := a
      a := t1 + t2
    hs := #[hs[0]! + a, hs[1]! + b, hs[2]! + c, hs[3]! + d, hs[4]! + e, hs[5]! + f, hs[6]! + g, hs[7]! + h]
  return String.join (hs.toList.map hex8)

/-! ## Suite metadata (from `cases.json`) -/

structure CaseMeta where
  id : String
  category : String
  reftestPairs : List (String × String)
  nodeIds : List String
  deriving Inhabited

partial def collectNodeIds (v : JVal) : List String :=
  let here := match v.field? "id" >>= JVal.asStr? with
    | some s => [s]
    | none => []
  let kids := ((v.field? "children" >>= JVal.asArr?).getD []).flatMap collectNodeIds
  here ++ kids

structure Suite where
  path : String
  sha256 : String
  metas : Array CaseMeta
  categories : List String

def loadSuite (p : String) : IO (Except String Suite) := do
  let fp := System.FilePath.mk p
  if !(← fp.pathExists) then return .error s!"suite file not found: {p}"
  let bytes ← IO.FS.readBinFile fp
  let raw ← IO.FS.readFile fp
  match parseJson raw with
  | .error e => return .error s!"suite parse error: {e}"
  | .ok doc =>
    let arr := (((doc.field? "cases").getD doc).asArr?).getD []
    let metas := arr.filterMap fun c => do
      let id ← c.field? "id" >>= JVal.asStr?
      let cat := (c.field? "category" >>= JVal.asStr?).getD "uncategorized"
      let pairs := ((c.field? "reftestPairs" >>= JVal.asArr?).getD []).filterMap fun pv =>
        match pv.asArr? with
        | some [a, b] => do pure (← a.asStr?, ← b.asStr?)
        | _ => none
      let nodeIds := match c.field? "root" with
        | some r => collectNodeIds r
        | none => []
      pure { id, category := cat, reftestPairs := pairs, nodeIds }
    if metas.isEmpty then return .error "suite has no cases"
    let cats := (metas.map (·.category)).eraseDups
    return .ok { path := p, sha256 := sha256Hex bytes, metas := metas.toArray, categories := cats }

/-! ## Engine result files -/

def canonicalEngines : List String := ["chromium", "android", "apple", "windows"]
def requiredEngines : List String := ["chromium", "android", "apple"]

structure EngineData where
  engine : String
  path : String
  status : String -- "loaded" | "missing_input" | "parse_error"
  required : Bool
  fileEngine : String := ""
  synthetic : Bool := false
  suiteSha : Option String := none
  errorMsg : Option String := none
  cases : Std.HashMap String (Std.HashMap String MilliRect) := {}
  aliasNote : Option String := none

def EngineData.loaded (d : EngineData) : Bool := d.status == "loaded"

def resolveEnginePath (dir engine : String) (explicit : Option String) : IO (Option String × Option String) := do
  match explicit with
  | some p => return (some p, none)
  | none =>
    let primary := (System.FilePath.mk dir / s!"{engine}-results.json").toString
    let alias := (System.FilePath.mk dir / s!"oracle-{engine}.json").toString
    let pOk ← (System.FilePath.mk primary).pathExists
    let aOk ← (System.FilePath.mk alias).pathExists
    if pOk && aOk then
      return (some primary, some s!"both {primary} and alias {alias} exist; using {primary}")
    else if pOk then return (some primary, none)
    else if aOk then return (some alias, some s!"loaded via alias name {alias}")
    else return (none, none)

def loadEngine (engine dir : String) (explicit : Option String) : IO EngineData := do
  let required := requiredEngines.contains engine
  let (pathOpt, note) ← resolveEnginePath dir engine explicit
  match pathOpt with
  | none =>
    return { engine, path := "", status := "missing_input", required }
  | some p =>
    let fp := System.FilePath.mk p
    if !(← fp.pathExists) then
      return { engine, path := p, status := "missing_input", required, aliasNote := note }
    let raw ← IO.FS.readFile fp
    match parseJson raw with
    | .error err =>
      return { engine, path := p, status := "parse_error", required, errorMsg := some err, aliasNote := note }
    | .ok doc =>
      let resultsObj := (doc.field? "results").getD doc
      let cases : Std.HashMap String (Std.HashMap String MilliRect) :=
        match resultsObj.asObj? with
        | some kvs => kvs.foldl (init := {}) fun m (cid, cv) => m.insert cid (decodeCaseNodes cv)
        | none =>
          match resultsObj.asArr? with
          | some arr => arr.foldl (init := {}) fun m item =>
              match item.field? "id" >>= JVal.asStr? with
              | some cid => m.insert cid (decodeCaseNodes item)
              | none => m
          | none => {}
      let synthetic := ((doc.field? "synthetic" >>= JVal.asBool?).getD false) ||
        ((doc.field? "provenance" >>= JVal.asStr?).map (fun s => (s.splitOn "synthetic").length != 1)).getD false
      return { engine, path := p, status := "loaded", required,
               fileEngine := (doc.field? "engine" >>= JVal.asStr?).getD "",
               synthetic, suiteSha := doc.field? "suiteSha256" >>= JVal.asStr?,
               cases, aliasNote := note }

/-! ## Coverage, pairwise and reftest evaluation -/

def toleranceMilli : Int := 1000 -- 1.000px cross-engine tolerance
def reftestToleranceMilli : Int := 0 -- reference-equality pairs must match exactly

structure Coverage where
  casesPresent : Nat := 0
  casesMissing : Nat := 0
  extraCases : Nat := 0
  nodesExpected : Nat := 0
  nodesPresent : Nat := 0
  nodesMissing : Nat := 0
  missingRanges : List String := []
  catMissing : List (String × Nat) := []

def bumpCat (xs : List (String × Nat)) (cat : String) : List (String × Nat) :=
  match xs with
  | [] => [(cat, 1)]
  | (c, n) :: rest => if c == cat then (c, n + 1) :: rest else (c, n) :: bumpCat rest cat

def computeCoverage (s : Suite) (d : EngineData) : Coverage := Id.run do
  if !d.loaded then
    return { casesMissing := s.metas.size,
             nodesExpected := s.metas.foldl (fun acc m => acc + m.nodeIds.length) 0,
             nodesMissing := s.metas.foldl (fun acc m => acc + m.nodeIds.length) 0,
             missingRanges := ["<all cases: engine input missing>"] }
  let mut cov : Coverage := {}
  let mut runStart : Option String := none
  let mut runEnd : String := ""
  let mut runCat : String := ""
  let mut ranges : Array String := #[]
  for m in s.metas do
    cov := { cov with nodesExpected := cov.nodesExpected + m.nodeIds.length }
    match d.cases[m.id]? with
    | some ns =>
      cov := { cov with casesPresent := cov.casesPresent + 1 }
      for nid in m.nodeIds do
        if ns.contains nid then cov := { cov with nodesPresent := cov.nodesPresent + 1 }
        else cov := { cov with nodesMissing := cov.nodesMissing + 1 }
      if let some st := runStart then
        ranges := ranges.push (if st == runEnd then st else s!"{st} … {runEnd}")
        runStart := none
    | none =>
      cov := { cov with casesMissing := cov.casesMissing + 1, nodesMissing := cov.nodesMissing + m.nodeIds.length,
                        catMissing := bumpCat cov.catMissing m.category }
      match runStart with
      | some _ =>
        if runCat == m.category then runEnd := m.id
        else
          ranges := ranges.push (if runStart == some runEnd then runEnd else s!"{runStart.getD ""} … {runEnd}")
          runStart := some m.id
          runEnd := m.id
          runCat := m.category
      | none =>
        runStart := some m.id
        runEnd := m.id
        runCat := m.category
  if let some st := runStart then
    ranges := ranges.push (if st == runEnd then st else s!"{st} … {runEnd}")
  let suiteIds : Std.HashMap String Unit := s.metas.foldl (fun m c => m.insert c.id ()) {}
  let extra := d.cases.fold (fun acc k _ => if suiteIds.contains k then acc else acc + 1) 0
  return { cov with extraCases := extra, missingRanges := ranges.toList }

structure Violation where
  caseId : String
  category : String
  nodeId : String
  detail : String
  dx : Int := 0
  dy : Int := 0
  dw : Int := 0
  dh : Int := 0
  maxDelta : Int := 0

structure CatStat where
  category : String
  matched : Nat := 0
  mismatched : Nat := 0
  missing : Nat := 0
  incomplete : Nat := 0
  maxDeltaMilli : Int := 0

def updCat (xs : List CatStat) (cat : String) (st : String) (dm : Int) : List CatStat :=
  let bump (c : CatStat) : CatStat :=
    let c := { c with maxDeltaMilli := intMax c.maxDeltaMilli dm }
    if st == "match" then { c with matched := c.matched + 1 }
    else if st == "mismatch" then { c with mismatched := c.mismatched + 1 }
    else if st == "incomplete_nodes" then { c with incomplete := c.incomplete + 1 }
    else { c with missing := c.missing + 1 }
  match xs with
  | [] => [bump { category := cat }]
  | c :: rest => if c.category == cat then bump c :: rest else c :: updCat rest cat st dm

structure PairReport where
  name : String
  engineA : String
  engineB : String
  status : String -- pass | fail | incomplete | missing_input | parse_error
  casesTotal : Nat := 0
  matched : Nat := 0
  mismatched : Nat := 0
  missingInA : Nat := 0
  missingInB : Nat := 0
  missingInBoth : Nat := 0
  incompleteNodes : Nat := 0
  nodesCompared : Nat := 0
  maxDeltaMilli : Int := 0
  cats : List CatStat := []
  violations : Array Violation := #[]
  caseStatus : Array String := #[]

def comparePair (s : Suite) (a b : EngineData) : PairReport := Id.run do
  let name := s!"{a.engine}_vs_{b.engine}"
  let base : PairReport := { name, engineA := a.engine, engineB := b.engine, status := "missing_input",
                             casesTotal := s.metas.size }
  if a.status == "parse_error" || b.status == "parse_error" then
    return { base with status := "parse_error", caseStatus := s.metas.map fun _ => "parse_error" }
  if !a.loaded || !b.loaded then
    let st := if !a.loaded && !b.loaded then "missing_in_both"
              else if !a.loaded then s!"missing_in_{a.engine}" else s!"missing_in_{b.engine}"
    return { base with caseStatus := s.metas.map fun _ => st,
                       missingInA := if !a.loaded then s.metas.size else 0,
                       missingInB := if !b.loaded then s.metas.size else 0 }
  let mut r := base
  let mut statuses : Array String := #[]
  for m in s.metas do
    let (st, dm) : String × Int :=
      match a.cases[m.id]?, b.cases[m.id]? with
      | none, none => ("missing_in_both", 0)
      | none, some _ => (s!"missing_in_{a.engine}", 0)
      | some _, none => (s!"missing_in_{b.engine}", 0)
      | some na, some nb => Id.run do
        let mut bad := false
        let mut gap := false
        let mut cmax : Int := 0
        for nid in m.nodeIds do
          match na[nid]?, nb[nid]? with
          | some ra, some rb =>
            let (_, _, _, _, d) := rectDelta ra rb
            cmax := intMax cmax d
            if d > toleranceMilli then bad := true
          | _, _ => gap := true
        return (if bad then "mismatch" else if gap then "incomplete_nodes" else "match", cmax)
    statuses := statuses.push st
    r := { r with maxDeltaMilli := intMax r.maxDeltaMilli dm, cats := updCat r.cats m.category st dm }
    if st == "match" then r := { r with matched := r.matched + 1 }
    else if st == "mismatch" then r := { r with mismatched := r.mismatched + 1 }
    else if st == "incomplete_nodes" then r := { r with incompleteNodes := r.incompleteNodes + 1 }
    else if st == "missing_in_both" then r := { r with missingInBoth := r.missingInBoth + 1 }
    else if st == s!"missing_in_{a.engine}" then r := { r with missingInA := r.missingInA + 1 }
    else r := { r with missingInB := r.missingInB + 1 }
    -- node-level detail for compared cases
    match a.cases[m.id]?, b.cases[m.id]? with
    | some na, some nb =>
      for nid in m.nodeIds do
        match na[nid]?, nb[nid]? with
        | some ra, some rb =>
          r := { r with nodesCompared := r.nodesCompared + 1 }
          let (dx, dy, dw, dh, d) := rectDelta ra rb
          if d > toleranceMilli && r.violations.size < 200 then
            r := { r with violations := r.violations.push {
              caseId := m.id, category := m.category, nodeId := nid,
              detail := s!"{a.engine} vs {b.engine} exceeds 1.000px", dx, dy, dw, dh, maxDelta := d } }
        | _, _ =>
          if r.violations.size < 200 then
            r := { r with violations := r.violations.push {
              caseId := m.id, category := m.category, nodeId := nid,
              detail := s!"node missing in {if (na[nid]?).isNone then a.engine else b.engine}" } }
    | _, _ => pure ()
  let status :=
    if r.mismatched > 0 then "fail"
    else if r.missingInA + r.missingInB + r.missingInBoth + r.incompleteNodes > 0 then "incomplete"
    else "pass"
  return { r with status, caseStatus := statuses }

structure ReftestResult where
  caseId : String
  subject : String
  reference : String
  status : String -- match | mismatch | missing_case | missing_node | missing_input
  deltaMilli : Int := 0
  deriving Inhabited

structure ReftestSummary where
  engine : String
  status : String -- pass | fail | incomplete | missing_input | parse_error
  pairCount : Nat := 0
  matched : Nat := 0
  mismatched : Nat := 0
  missing : Nat := 0
  maxDeltaMilli : Int := 0
  results : Array ReftestResult := #[]

def evaluateReftests (s : Suite) (d : EngineData) : ReftestSummary := Id.run do
  let mut out : ReftestSummary := { engine := d.engine, status := d.status }
  for m in s.metas do
    for (sid, rid) in m.reftestPairs do
      out := { out with pairCount := out.pairCount + 1 }
      let res : ReftestResult :=
        if !d.loaded then { caseId := m.id, subject := sid, reference := rid, status := "missing_input" }
        else match d.cases[m.id]? with
          | none => { caseId := m.id, subject := sid, reference := rid, status := "missing_case" }
          | some ns =>
            match ns[sid]?, ns[rid]? with
            | some rs, some rr =>
              let (_, _, _, _, dm) := rectDelta rs rr
              { caseId := m.id, subject := sid, reference := rid,
                status := if dm ≤ reftestToleranceMilli then "match" else "mismatch", deltaMilli := dm }
            | _, _ => { caseId := m.id, subject := sid, reference := rid, status := "missing_node" }
      out := { out with results := out.results.push res, maxDeltaMilli := intMax out.maxDeltaMilli res.deltaMilli }
      if res.status == "match" then out := { out with matched := out.matched + 1 }
      else if res.status == "mismatch" then out := { out with mismatched := out.mismatched + 1 }
      else out := { out with missing := out.missing + 1 }
  if d.loaded then
    let st := if out.mismatched > 0 then "fail" else if out.missing > 0 then "incomplete" else "pass"
    out := { out with status := st }
  return out

/-! ## Serialization helpers -/

def escChars : List Char → List Char
  | [] => []
  | '"' :: cs => '\\' :: '"' :: escChars cs
  | '\\' :: cs => '\\' :: '\\' :: escChars cs
  | '\n' :: cs => '\\' :: 'n' :: escChars cs
  | '\r' :: cs => '\\' :: 'r' :: escChars cs
  | '\t' :: cs => '\\' :: 't' :: escChars cs
  | c :: cs => c :: escChars cs

def js (s : String) : String := "\"" ++ String.ofList (escChars s.toList) ++ "\""
def jsOpt : Option String → String
  | some s => js s
  | none => "null"
def jsb (b : Bool) : String := if b then "true" else "false"
def jsArr (xs : List String) : String := "[" ++ ", ".intercalate xs ++ "]"

def violationJson (v : Violation) : String :=
  s!"\{\"caseId\": {js v.caseId}, \"category\": {js v.category}, \"nodeId\": {js v.nodeId}, \"detail\": {js v.detail}, " ++
  s!"\"dxPx\": {js (formatMilliPx v.dx)}, \"dyPx\": {js (formatMilliPx v.dy)}, \"dwPx\": {js (formatMilliPx v.dw)}, " ++
  s!"\"dhPx\": {js (formatMilliPx v.dh)}, \"maxDeltaMilli\": {v.maxDelta}}"

def catJson (c : CatStat) : String :=
  s!"\{\"category\": {js c.category}, \"matched\": {c.matched}, \"mismatched\": {c.mismatched}, " ++
  s!"\"missing\": {c.missing}, \"incompleteNodes\": {c.incomplete}, \"maxDeltaPx\": {js (formatMilliPx c.maxDeltaMilli)}}"

def pairJson (p : PairReport) : String :=
  "    {\n" ++
  s!"      \"pair\": {js p.name}, \"engineA\": {js p.engineA}, \"engineB\": {js p.engineB}, \"status\": {js p.status},\n" ++
  s!"      \"casesTotal\": {p.casesTotal}, \"matched\": {p.matched}, \"mismatched\": {p.mismatched}, " ++
  s!"\"missingIn{p.engineA}\": {p.missingInA}, \"missingIn{p.engineB}\": {p.missingInB}, \"missingInBoth\": {p.missingInBoth}, " ++
  s!"\"incompleteNodes\": {p.incompleteNodes},\n" ++
  s!"      \"nodesCompared\": {p.nodesCompared}, \"maxDeltaPx\": {js (formatMilliPx p.maxDeltaMilli)}, \"maxDeltaMilli\": {p.maxDeltaMilli},\n" ++
  s!"      \"categories\": {jsArr (p.cats.map catJson)},\n" ++
  s!"      \"violationsShown\": {min p.violations.size 50}, \"violations\": {jsArr ((p.violations.toList.take 50).map violationJson)}\n" ++
  "    }"

def engineJson (s : Suite) (d : EngineData) (cov : Coverage) (rf : ReftestSummary) : String :=
  let bound := match d.suiteSha with
    | none => "unknown"
    | some h => if h == s.sha256 then "match" else "mismatch"
  "    {\n" ++
  s!"      \"engine\": {js d.engine}, \"required\": {jsb d.required}, \"status\": {js d.status}, \"path\": {js d.path},\n" ++
  s!"      \"fileEngine\": {js d.fileEngine}, \"synthetic\": {jsb d.synthetic}, \"suiteSha256InFile\": {jsOpt d.suiteSha}, \"suiteBinding\": {js bound},\n" ++
  s!"      \"aliasNote\": {jsOpt d.aliasNote}, \"parseError\": {jsOpt d.errorMsg},\n" ++
  s!"      \"coverage\": \{\"casesPresent\": {cov.casesPresent}, \"casesMissing\": {cov.casesMissing}, \"extraCases\": {cov.extraCases}, " ++
  s!"\"nodesExpected\": {cov.nodesExpected}, \"nodesPresent\": {cov.nodesPresent}, \"nodesMissing\": {cov.nodesMissing}, " ++
  s!"\"missingRanges\": {jsArr (cov.missingRanges.map js)}},\n" ++
  s!"      \"reftests\": \{\"status\": {js rf.status}, \"pairCount\": {rf.pairCount}, \"matched\": {rf.matched}, " ++
  s!"\"mismatched\": {rf.mismatched}, \"missing\": {rf.missing}, \"maxDeltaPx\": {js (formatMilliPx rf.maxDeltaMilli)}}\n" ++
  "    }"

/-! ## Markdown report -/

def renderMarkdown (s : Suite) (mode verdict : String) (reasons : List String)
    (engines : List (EngineData × Coverage × ReftestSummary)) (pairs : List PairReport) : String := Id.run do
  let nodeTotal := s.metas.foldl (fun acc m => acc + m.nodeIds.length) 0
  let pairTotal := s.metas.foldl (fun acc m => acc + m.reftestPairs.length) 0
  let present := engines.filter (fun (d, _, _) => d.loaded) |>.map (fun (d, _, _) => s!"`{d.engine}`")
  let absent := engines.filter (fun (d, _, _) => !d.loaded) |>.map (fun (d, _, _) => s!"`{d.engine}` ({d.status})")
  let mut L : Array String := #[
    "# Lakeport CSS Conformance Oracle Report",
    "",
    s!"- **Overall verdict**: `{verdict}`",
    s!"- **Mode**: {mode}",
    s!"- **Engines present**: {if present.isEmpty then "none" else ", ".intercalate present}",
    s!"- **Engines absent / unusable**: {if absent.isEmpty then "none" else ", ".intercalate absent}",
    s!"- **Suite**: `{s.path}` — {s.metas.size} cases, {nodeTotal} measured boxes, {pairTotal} internal reference-equality pairs, {s.categories.length} categories",
    s!"- **Suite sha256**: `{s.sha256}`",
    "- **Cross-engine tolerance**: `|Δx|, |Δy|, |Δw|, |Δh| ≤ 1.000px` (exact integer millipixels)",
    "- **Reftest tolerance**: exact (`0.000px`, 0 millipixels)",
    "",
    "### Cases covered per engine",
    "",
    "| Engine | Required | Input | Cases covered | Cases missing | Boxes present / expected | Extra (stale) cases | Suite binding | Synthetic |",
    "| :--- | :---: | :--- | ---: | ---: | ---: | ---: | :--- | :---: |"]
  for (d, cov, _) in engines do
    let bound := match d.suiteSha with
      | none => "unknown (no `suiteSha256` in file)"
      | some h => if h == s.sha256 then "match" else "**mismatch**"
    L := L.push s!"| `{d.engine}` | {if d.required then "yes" else "optional"} | `{d.status}` | {cov.casesPresent} / {s.metas.size} | {cov.casesMissing} | {cov.nodesPresent} / {cov.nodesExpected} | {cov.extraCases} | {bound} | {if d.synthetic then "**yes**" else "no"} |"
  L := L.push ""
  L := L.push "### Why this verdict"
  L := L.push ""
  for r in reasons do L := L.push s!"- {r}"
  L := L ++ #["", "## Internal reference-equality pairs per engine", "",
    "| Engine | Status | Pairs | Match | Mismatch | Missing | Max Δ (px) |",
    "| :--- | :--- | ---: | ---: | ---: | ---: | ---: |"]
  for (d, _, rf) in engines do
    L := L.push s!"| `{d.engine}` | `{rf.status}` | {rf.pairCount} | {rf.matched} | {rf.mismatched} | {rf.missing} | `{formatMilliPx rf.maxDeltaMilli}` |"
  L := L ++ #["", "| # | Case | Subject == Reference | " ++ " | ".intercalate (engines.map fun (d, _, _) => s!"`{d.engine}`") ++ " |",
              "| ---: | :--- | :--- | " ++ " | ".intercalate (engines.map fun _ => ":---") ++ " |"]
  let firstRf := (engines.head?.map fun (_, _, rf) => rf.results).getD #[]
  for k in [0:firstRf.size] do
    let r0 := firstRf[k]!
    let cells := engines.map fun (_, _, rf) =>
      match rf.results[k]? with
      | some r => if r.status == "mismatch" then s!"mismatch ({formatMilliPx r.deltaMilli}px)" else r.status
      | none => "n/a"
    L := L.push (s!"| {k + 1} | `{r0.caseId}` | `{r0.subject}` == `{r0.reference}` | " ++ " | ".intercalate cells ++ " |")
  L := L ++ #["", "## Pairwise comparisons", "",
    "| Pair | Status | Match | Mismatch | Missing in A | Missing in B | Missing in both | Incomplete nodes | Boxes compared | Max Δ (px) |",
    "| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"]
  for p in pairs do
    L := L.push s!"| `{p.name}` | `{p.status}` | {p.matched} | {p.mismatched} | {p.missingInA} | {p.missingInB} | {p.missingInBoth} | {p.incompleteNodes} | {p.nodesCompared} | `{formatMilliPx p.maxDeltaMilli}` |"
  L := L ++ #["", "## Per-category status (matched / mismatched / missing)", "",
    "| Category | Cases | " ++ " | ".intercalate (pairs.map fun p => s!"`{p.name}`") ++ " |",
    "| :--- | ---: | " ++ " | ".intercalate (pairs.map fun _ => ":---") ++ " |"]
  for cat in s.categories do
    let n := (s.metas.filter fun m => m.category == cat).size
    let cells := pairs.map fun p =>
      match p.cats.find? (·.category == cat) with
      | some c => s!"{c.matched} / {c.mismatched} / {c.missing + c.incomplete}"
      | none => s!"0 / 0 / {n}"
    L := L.push (s!"| `{cat}` | {n} | " ++ " | ".intercalate cells ++ " |")
  L := L ++ #["", "## Missing coverage by engine", ""]
  for (d, cov, _) in engines do
    if cov.casesMissing > 0 then
      L := L.push s!"- `{d.engine}` is missing {cov.casesMissing} suite cases (status `{d.status}`):"
      for rg in cov.missingRanges.take 40 do L := L.push s!"  - `{rg}`"
    else if cov.nodesMissing > 0 then
      L := L.push s!"- `{d.engine}` covers every case but is missing {cov.nodesMissing} boxes."
    else
      L := L.push s!"- `{d.engine}`: complete coverage ({cov.casesPresent} cases, {cov.nodesPresent} boxes)."
    if let some note := d.aliasNote then L := L.push s!"  - note: {note}"
  for p in pairs do
    if !p.violations.isEmpty then
      L := L ++ #["", s!"### Mismatches / missing boxes in `{p.name}` (first {min p.violations.size 20} shown)", "",
        "| Case | Box | Δx | Δy | Δw | Δh | Detail |", "| :--- | :--- | ---: | ---: | ---: | ---: | :--- |"]
      for v in p.violations.toList.take 20 do
        L := L.push s!"| `{v.caseId}` | `{v.nodeId}` | `{formatMilliPx v.dx}` | `{formatMilliPx v.dy}` | `{formatMilliPx v.dw}` | `{formatMilliPx v.dh}` | {v.detail} |"
  L := L ++ #["", "---", "",
    "This report compares measured result files only. A model proof or generator expectation is not a runtime",
    "conformance measurement; engines or cases without measurements are reported as missing, never as passing."]
  return "\n".intercalate L.toList ++ "\n"

/-! ## CLI -/

structure CliOpts where
  oracleDir : String := "examples/css-conformance-gallery/oracle"
  cases : Option String := none
  paths : List (String × String) := []
  outJson : Option String := none
  outMd : Option String := none

def parseCli : List String → CliOpts → Except String CliOpts
  | "--oracle-dir" :: v :: rest, o => parseCli rest { o with oracleDir := v }
  | "--cases" :: v :: rest, o => parseCli rest { o with cases := some v }
  | "--out-json" :: v :: rest, o => parseCli rest { o with outJson := some v }
  | "--out-md" :: v :: rest, o => parseCli rest { o with outMd := some v }
  | flag :: v :: rest, o =>
    let eng := flag.drop 2 |>.toString
    if flag.startsWith "--" && canonicalEngines.contains eng then
      parseCli rest { o with paths := o.paths ++ [(eng, v)] }
    else .error s!"unknown or incomplete argument: {flag}"
  | [flag], _ => .error s!"unknown or incomplete argument: {flag}"
  | [], o => .ok o

def main (args : List String) : IO UInt32 := do
  let opts ← match parseCli args {} with
    | .ok o => pure o
    | .error e =>
      IO.eprintln s!"ERROR: {e}"
      IO.eprintln "usage: compare-oracles [--oracle-dir DIR] [--cases cases.json] [--chromium|--android|--apple|--windows PATH] [--out-json PATH] [--out-md PATH]"
      return 3
  let dir := opts.oracleDir
  let casesPath := opts.cases.getD (System.FilePath.mk dir / "cases.json").toString
  let suite ← match ← loadSuite casesPath with
    | .ok s => pure s
    | .error e =>
      IO.eprintln s!"ERROR: {e}"
      return 3
  let mut engines : List EngineData := []
  for eng in canonicalEngines do
    let explicit := (opts.paths.find? (·.1 == eng)).map Prod.snd
    engines := engines ++ [← loadEngine eng dir explicit]
  let windowsPresent := engines.any fun d => d.engine == "windows" && d.status != "missing_input"
  -- Engines that participate in pairwise audit: the 3 required ones, plus windows when present.
  let audited := engines.filter fun d => d.required || (d.engine == "windows" && windowsPresent)
  let rec combos : List EngineData → List (EngineData × EngineData)
    | [] => []
    | x :: xs => xs.map (fun y => (x, y)) ++ combos xs
  let pairs := (combos audited).map fun (a, b) => comparePair suite a b
  let evals := audited.map fun d => (d, computeCoverage suite d, evaluateReftests suite d)
  let loadedRequired := (engines.filter fun d => d.required && d.loaded).length
  let mode :=
    if windowsPresent then s!"4-engine (chromium, android, apple, windows; {pairs.length} pairs)"
    else s!"3-engine (chromium, android, apple; {pairs.length} pairs; no windows result file present)"
  -- Verdict
  let mut reasons : Array String := #[]
  let mut failed := false
  let mut incomplete := false
  for (d, cov, rf) in evals do
    if d.status == "parse_error" then
      failed := true
      reasons := reasons.push s!"`{d.engine}` result file failed to parse: {d.errorMsg.getD ""}"
    else if !d.loaded then
      incomplete := true
      reasons := reasons.push s!"`{d.engine}` result file is missing (expected `{d.engine}-results.json` or `oracle-{d.engine}.json`); its cases are unknown, not passing."
    else
      if cov.casesMissing > 0 then
        incomplete := true
        reasons := reasons.push s!"`{d.engine}` covers only {cov.casesPresent} of {suite.metas.size} cases ({cov.casesMissing} missing)."
      if cov.nodesMissing > 0 && cov.casesMissing == 0 then
        incomplete := true
        reasons := reasons.push s!"`{d.engine}` is missing {cov.nodesMissing} boxes in covered cases."
      if cov.extraCases > 0 then
        reasons := reasons.push s!"`{d.engine}` contains {cov.extraCases} case ids not in this suite (stale or foreign results; ignored)."
      match d.suiteSha with
      | some h =>
        if h != suite.sha256 then
          incomplete := true
          reasons := reasons.push s!"`{d.engine}` was measured against a different suite (suiteSha256 {h.take 12}… ≠ {suite.sha256.take 12}…)."
      | none =>
        reasons := reasons.push s!"`{d.engine}` does not record which suite revision it measured (no `suiteSha256`); binding is unknown."
      if rf.status == "fail" then
        failed := true
        reasons := reasons.push s!"`{d.engine}` fails {rf.mismatched} of {rf.pairCount} internal reference-equality pairs."
      else if rf.status == "incomplete" then
        incomplete := true
        reasons := reasons.push s!"`{d.engine}` measured {rf.matched} of {rf.pairCount} reference-equality pairs ({rf.missing} unmeasured)."
  for p in pairs do
    if p.status == "fail" then
      failed := true
      reasons := reasons.push s!"`{p.name}` has {p.mismatched} mismatching cases beyond 1.000px."
    else if p.status == "incomplete" then
      incomplete := true
      reasons := reasons.push s!"`{p.name}` compared {p.matched + p.mismatched} of {p.casesTotal} cases ({p.matched} match); the rest are missing in at least one engine."
  let synthetic := evals.any fun (d, _, _) => d.synthetic
  if synthetic then
    reasons := reasons.push "At least one input is marked synthetic; synthetic data is a code-path test, never a measurement."
  if loadedRequired < requiredEngines.length then incomplete := true
  let verdict :=
    if failed then "fail"
    else if synthetic then "not_evidence"
    else if incomplete then "incomplete"
    else "pass"
  if reasons.isEmpty then
    reasons := reasons.push "All required engines cover every case and box, all pairs match within 1.000px, and all reftests match exactly."
  -- JSON
  let nodeTotal := suite.metas.foldl (fun acc m => acc + m.nodeIds.length) 0
  let pairTotal := suite.metas.foldl (fun acc m => acc + m.reftestPairs.length) 0
  let caseRows := (List.range suite.metas.size).map fun k =>
    let m := suite.metas[k]!
    let engs := evals.map fun (d, _, _) =>
      s!"{js d.engine}: {js (if d.loaded && (d.cases[m.id]?).isSome then "present" else "missing")}"
    let prs := pairs.map fun p => s!"{js p.name}: {js (p.caseStatus[k]?.getD "unknown")}"
    s!"    \{\"id\": {js m.id}, \"category\": {js m.category}, \"engines\": \{{", ".intercalate engs}}, \"pairs\": \{{", ".intercalate prs}}}"
  let rfRows := evals.map fun (d, _, rf) =>
    s!"    {js d.engine}: [" ++ ", ".intercalate (rf.results.toList.map fun r =>
      s!"\{\"caseId\": {js r.caseId}, \"subject\": {js r.subject}, \"reference\": {js r.reference}, \"status\": {js r.status}, \"deltaPx\": {js (formatMilliPx r.deltaMilli)}}") ++ "]"
  let jsonOut :=
    "{\n" ++
    "  \"schema\": \"lakeport-css-conformance-report/2\",\n" ++
    s!"  \"verdict\": {js verdict},\n" ++
    s!"  \"status\": {js verdict},\n" ++
    s!"  \"mode\": {js mode},\n" ++
    s!"  \"enginesPresent\": {jsArr ((evals.filter fun (d, _, _) => d.loaded).map fun (d, _, _) => js d.engine)},\n" ++
    s!"  \"enginesAbsent\": {jsArr ((evals.filter fun (d, _, _) => !d.loaded).map fun (d, _, _) => js d.engine)},\n" ++
    s!"  \"containsSyntheticInput\": {jsb synthetic},\n" ++
    s!"  \"reasons\": {jsArr (reasons.toList.map js)},\n" ++
    s!"  \"suite\": \{\"path\": {js suite.path}, \"sha256\": {js suite.sha256}, \"caseCount\": {suite.metas.size}, \"boxCount\": {nodeTotal}, \"reftestPairCount\": {pairTotal}, \"categories\": {jsArr (suite.categories.map js)}},\n" ++
    "  \"tolerancePx\": \"1.000\",\n  \"toleranceMilli\": 1000,\n  \"reftestToleranceMilli\": 0,\n" ++
    "  \"engines\": [\n" ++ ",\n".intercalate (evals.map fun (d, cov, rf) => engineJson suite d cov rf) ++ "\n  ],\n" ++
    "  \"pairwise\": [\n" ++ ",\n".intercalate (pairs.map pairJson) ++ "\n  ],\n" ++
    "  \"reftestPairs\": {\n" ++ ",\n".intercalate rfRows ++ "\n  },\n" ++
    "  \"cases\": [\n" ++ ",\n".intercalate caseRows ++ "\n  ]\n" ++
    "}\n"
  let md := renderMarkdown suite mode verdict reasons.toList evals pairs
  let jsonPath := System.FilePath.mk (opts.outJson.getD (System.FilePath.mk dir / "conformance-report.json").toString)
  let mdPath := System.FilePath.mk (opts.outMd.getD (System.FilePath.mk dir / "CONFORMANCE-REPORT.md").toString)
  if let some p := jsonPath.parent then IO.FS.createDirAll p
  if let some p := mdPath.parent then IO.FS.createDirAll p
  IO.FS.writeFile jsonPath jsonOut
  IO.FS.writeFile mdPath md
  IO.println s!"Conformance report [{verdict}] {mode}; suite {suite.metas.size} cases / {nodeTotal} boxes / {pairTotal} reftest pairs -> {jsonPath}, {mdPath}"
  for (d, cov, rf) in evals do
    IO.println s!"  {d.engine}: {d.status}, cases {cov.casesPresent}/{suite.metas.size}, boxes {cov.nodesPresent}/{cov.nodesExpected}, reftests {rf.matched}/{rf.pairCount} ({rf.status})"
  for p in pairs do
    IO.println s!"  {p.name}: {p.status} (match {p.matched}, mismatch {p.mismatched}, missing {p.missingInA + p.missingInB + p.missingInBoth}, incomplete {p.incompleteNodes}, max {formatMilliPx p.maxDeltaMilli}px)"
  return if verdict == "pass" then 0 else if verdict == "fail" then 1 else 2
