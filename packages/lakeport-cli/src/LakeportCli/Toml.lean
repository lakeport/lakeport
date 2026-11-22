import Lean.Data.Json
import LakeportCli.Types

namespace LakeportCli.Toml

/-! ## Internal AST for TOML Table / Array-of-Tables Assembly -/

private inductive TomlVal where
  | str (s : String)
  | int (n : Int)
  | jsonNum (n : Lean.JsonNumber)
  | floatVal (f : Float)
  | bool (b : Bool)
  | arr (xs : Array TomlVal)
  | table (fields : Array (String × TomlVal)) (explicit : Bool) (inline : Bool)
  | aot (items : Array (Array (String × TomlVal)))
  deriving Inhabited

private partial def tomlValToJson : TomlVal → Lean.Json
  | .str s => .str s
  | .int n => Lean.toJson n
  | .jsonNum n => .num n
  | .floatVal f => Lean.toJson f
  | .bool b => .bool b
  | .arr xs => .arr (xs.map tomlValToJson)
  | .table fields _ _ =>
    Lean.Json.mkObj (fields.toList.map fun (k, v) => (k, tomlValToJson v))
  | .aot items =>
    .arr (items.map fun fields =>
      Lean.Json.mkObj (fields.toList.map fun (k, v) => (k, tomlValToJson v)))

/-! ## Source Position Indexing -/

private structure LexCtx where
  path : String
  chars : Array Char
  lineStarts : Array Nat

private def mkLexCtx (src : String) (path : String) : LexCtx := Id.run do
  let chars := src.toList.toArray
  let mut starts : Array Nat := #[0]
  for i in [0:chars.size] do
    if chars[i]! == '\n' then
      starts := starts.push (i + 1)
  return { path, chars, lineStarts := starts }

private def posAt (ctx : LexCtx) (idx : Nat) : Nat × Nat := Id.run do
  let mut lo : Nat := 0
  let mut hi : Nat := ctx.lineStarts.size
  while lo + 1 < hi do
    let mid := (lo + hi) / 2
    if ctx.lineStarts[mid]! <= idx then
      lo := mid
    else
      hi := mid
  let lineStart := ctx.lineStarts[lo]!
  return (lo + 1, idx - lineStart + 1)

private def errAt (ctx : LexCtx) (idx : Nat) (msg : String) : Except String α :=
  let (l, c) := posAt ctx idx
  .error s!"{ctx.path}:{l}:{c}: {msg}"

/-! ## Character Helpers -/

@[inline] private def isBareKeyChar (c : Char) : Bool :=
  ('A' <= c && c <= 'Z') || ('a' <= c && c <= 'z') || ('0' <= c && c <= '9') || c == '_' || c == '-'

@[inline] private def isInlineWs (c : Char) : Bool :=
  c == ' ' || c == '\t'

private def hexDigitVal? (c : Char) : Option Nat :=
  if '0' <= c && c <= '9' then some (c.toNat - '0'.toNat)
  else if 'a' <= c && c <= 'f' then some (10 + c.toNat - 'a'.toNat)
  else if 'A' <= c && c <= 'F' then some (10 + c.toNat - 'A'.toNat)
  else none

private def sliceString (chars : Array Char) (start stop : Nat) : String :=
  String.ofList (chars.extract start stop).toList

private def skipInlineWs (ctx : LexCtx) (i : Nat) : Nat := Id.run do
  let mut j := i
  while j < ctx.chars.size && isInlineWs ctx.chars[j]! do
    j := j + 1
  return j

private def skipComment (ctx : LexCtx) (i : Nat) : Except String Nat := do
  let mut j := i + 1
  while j < ctx.chars.size && ctx.chars[j]! != '\n' do
    let c := ctx.chars[j]!
    if c == '\r' then
      if j + 1 < ctx.chars.size && ctx.chars[j + 1]! == '\n' then
        return j
      else
        errAt ctx j "bare carriage return in comment"
    if (c.toNat < 0x20 && c != '\t') || c.toNat == 0x7f then
      errAt ctx j "control character in comment"
    j := j + 1
  return j

private def skipWsAndComments (ctx : LexCtx) (i : Nat) : Except String Nat := do
  let mut j := i
  while j < ctx.chars.size do
    let c := ctx.chars[j]!
    if c == ' ' || c == '\t' || c == '\n' then
      j := j + 1
    else if c == '\r' then
      if j + 1 < ctx.chars.size && ctx.chars[j + 1]! == '\n' then
        j := j + 2
      else
        errAt ctx j "bare carriage return"
    else if c == '#' then
      j ← skipComment ctx j
    else
      break
  return j

private def expectStatementEnd (ctx : LexCtx) (i : Nat) : Except String Nat := do
  let mut j := skipInlineWs ctx i
  if j < ctx.chars.size && ctx.chars[j]! == '#' then
    j ← skipComment ctx j
  if j >= ctx.chars.size then
    return j
  if ctx.chars[j]! == '\n' then
    return j + 1
  if ctx.chars[j]! == '\r' && j + 1 < ctx.chars.size && ctx.chars[j + 1]! == '\n' then
    return j + 2
  errAt ctx j s!"unexpected character '{ctx.chars[j]!}' after statement"

/-! ## String & Key Parsers -/

private def parseUnicodeEscape (ctx : LexCtx) (i : Nat) (count : Nat) : Except String (Char × Nat) := do
  if i + count > ctx.chars.size then
    errAt ctx i "incomplete unicode escape"
  let mut code : Nat := 0
  for k in [0:count] do
    match hexDigitVal? ctx.chars[i + k]! with
    | some d => code := code * 16 + d
    | none => errAt ctx (i + k) "invalid hex digit in unicode escape"
  if (0xD800 <= code && code <= 0xDFFF) || code > 0x10FFFF then
    errAt ctx i "invalid unicode scalar value"
  return (Char.ofNat code, i + count)

private def parseBasicString (ctx : LexCtx) (i : Nat) : Except String (String × Nat) := do
  -- `i` points at opening `"`
  let mut j := i + 1
  let mut acc : Array Char := #[]
  while j < ctx.chars.size do
    let c := ctx.chars[j]!
    if c == '"' then
      return (String.ofList acc.toList, j + 1)
    if c == '\n' || c == '\r' then
      errAt ctx j "unterminated basic string before newline"
    if (c.toNat < 0x20 && c != '\t') || c.toNat == 0x7f then
      errAt ctx j "unescaped control character in basic string"
    if c == '\\' then
      if j + 1 >= ctx.chars.size then
        errAt ctx j "unterminated escape sequence"
      let esc := ctx.chars[j + 1]!
      match esc with
      | 'b' => acc := acc.push (Char.ofNat 0x08); j := j + 2
      | 't' => acc := acc.push '\t'; j := j + 2
      | 'n' => acc := acc.push '\n'; j := j + 2
      | 'f' => acc := acc.push (Char.ofNat 0x0c); j := j + 2
      | 'r' => acc := acc.push '\r'; j := j + 2
      | 'e' => acc := acc.push (Char.ofNat 0x1b); j := j + 2
      | '"' => acc := acc.push '"'; j := j + 2
      | '\\' => acc := acc.push '\\'; j := j + 2
      | 'u' =>
        let (ch, j') ← parseUnicodeEscape ctx (j + 2) 4
        acc := acc.push ch; j := j'
      | 'U' =>
        let (ch, j') ← parseUnicodeEscape ctx (j + 2) 8
        acc := acc.push ch; j := j'
      | _ => errAt ctx (j + 1) s!"unknown escape '\\{esc}'"
    else
      acc := acc.push c
      j := j + 1
  errAt ctx i "unterminated basic string"

private def parseMultilineBasicString (ctx : LexCtx) (i : Nat) : Except String (String × Nat) := do
  -- `i` points at opening `"""`
  let mut j := i + 3
  if j < ctx.chars.size && ctx.chars[j]! == '\n' then
    j := j + 1
  else if j + 1 < ctx.chars.size && ctx.chars[j]! == '\r' && ctx.chars[j + 1]! == '\n' then
    j := j + 2
  let mut acc : Array Char := #[]
  while j < ctx.chars.size do
    let c := ctx.chars[j]!
    if c == '"' && j + 2 < ctx.chars.size && ctx.chars[j + 1]! == '"' && ctx.chars[j + 2]! == '"' then
      -- Count consecutive quotes (3..5 allowed; >= 6 is syntax error in TOML)
      let mut q := 0
      while j + q < ctx.chars.size && ctx.chars[j + q]! == '"' && q < 6 do
        q := q + 1
      if q >= 6 then
        errAt ctx j "too many consecutive quotes in multiline string"
      for _ in [0 : q - 3] do
        acc := acc.push '"'
      return (String.ofList acc.toList, j + q)
    if c == '\r' then
      if j + 1 < ctx.chars.size && ctx.chars[j + 1]! == '\n' then
        acc := acc.push '\n'
        j := j + 2
      else
        errAt ctx j "bare carriage return in multiline string"
    else if (c.toNat < 0x20 && c != '\t' && c != '\n') || c.toNat == 0x7f then
      errAt ctx j "unescaped control character in multiline string"
    else if c == '\\' then
      if j + 1 >= ctx.chars.size then
        errAt ctx j "unterminated escape in multiline string"
      -- Check line-ending backslash
      let mut k := j + 1
      while k < ctx.chars.size && (ctx.chars[k]! == ' ' || ctx.chars[k]! == '\t') do
        k := k + 1
      if k < ctx.chars.size && (ctx.chars[k]! == '\n' ||
          (ctx.chars[k]! == '\r' && k + 1 < ctx.chars.size && ctx.chars[k + 1]! == '\n')) then
        while k < ctx.chars.size do
          let wc := ctx.chars[k]!
          if wc == ' ' || wc == '\t' || wc == '\n' then
            k := k + 1
          else if wc == '\r' && k + 1 < ctx.chars.size && ctx.chars[k + 1]! == '\n' then
            k := k + 2
          else
            break
        j := k
      else
        let esc := ctx.chars[j + 1]!
        match esc with
        | 'b' => acc := acc.push (Char.ofNat 0x08); j := j + 2
        | 't' => acc := acc.push '\t'; j := j + 2
        | 'n' => acc := acc.push '\n'; j := j + 2
        | 'f' => acc := acc.push (Char.ofNat 0x0c); j := j + 2
        | 'r' => acc := acc.push '\r'; j := j + 2
        | 'e' => acc := acc.push (Char.ofNat 0x1b); j := j + 2
        | '"' => acc := acc.push '"'; j := j + 2
        | '\\' => acc := acc.push '\\'; j := j + 2
        | 'u' =>
          let (ch, j') ← parseUnicodeEscape ctx (j + 2) 4
          acc := acc.push ch; j := j'
        | 'U' =>
          let (ch, j') ← parseUnicodeEscape ctx (j + 2) 8
          acc := acc.push ch; j := j'
        | _ => errAt ctx (j + 1) s!"unknown escape '\\{esc}'"
    else
      acc := acc.push c
      j := j + 1
  errAt ctx i "unterminated multiline basic string"

private def parseLiteralString (ctx : LexCtx) (i : Nat) : Except String (String × Nat) := do
  let mut j := i + 1
  let mut acc : Array Char := #[]
  while j < ctx.chars.size do
    let c := ctx.chars[j]!
    if c == '\'' then
      return (String.ofList acc.toList, j + 1)
    if c == '\n' || c == '\r' then
      errAt ctx j "unterminated literal string before newline"
    if (c.toNat < 0x20 && c != '\t') || c.toNat == 0x7f then
      errAt ctx j "control character in literal string"
    acc := acc.push c
    j := j + 1
  errAt ctx i "unterminated literal string"

private def parseMultilineLiteralString (ctx : LexCtx) (i : Nat) : Except String (String × Nat) := do
  let mut j := i + 3
  if j < ctx.chars.size && ctx.chars[j]! == '\n' then
    j := j + 1
  else if j + 1 < ctx.chars.size && ctx.chars[j]! == '\r' && ctx.chars[j + 1]! == '\n' then
    j := j + 2
  let mut acc : Array Char := #[]
  while j < ctx.chars.size do
    let c := ctx.chars[j]!
    if c == '\'' && j + 2 < ctx.chars.size && ctx.chars[j + 1]! == '\'' && ctx.chars[j + 2]! == '\'' then
      let mut q := 0
      while j + q < ctx.chars.size && ctx.chars[j + q]! == '\'' && q < 6 do
        q := q + 1
      if q >= 6 then
        errAt ctx j "too many consecutive single quotes in multiline literal string"
      for _ in [0 : q - 3] do
        acc := acc.push '\''
      return (String.ofList acc.toList, j + q)
    if c == '\r' then
      if j + 1 < ctx.chars.size && ctx.chars[j + 1]! == '\n' then
        acc := acc.push '\n'
        j := j + 2
      else
        errAt ctx j "bare carriage return in multiline literal string"
    else if (c.toNat < 0x20 && c != '\t' && c != '\n') || c.toNat == 0x7f then
      errAt ctx j "control character in multiline literal string"
    else
      acc := acc.push c
      j := j + 1
  errAt ctx i "unterminated multiline literal string"

private def hasThreeAt (ctx : LexCtx) (i : Nat) (ch : Char) : Bool :=
  i + 2 < ctx.chars.size && ctx.chars[i]! == ch && ctx.chars[i + 1]! == ch && ctx.chars[i + 2]! == ch

private def parseSimpleKey (ctx : LexCtx) (i : Nat) : Except String (String × Nat) := do
  if i >= ctx.chars.size then
    errAt ctx i "expected key"
  let c := ctx.chars[i]!
  if c == '"' then
    if hasThreeAt ctx i '"' then
      errAt ctx i "multiline string not allowed as key"
    parseBasicString ctx i
  else if c == '\'' then
    if hasThreeAt ctx i '\'' then
      errAt ctx i "multiline literal string not allowed as key"
    parseLiteralString ctx i
  else if isBareKeyChar c then
    let mut j := i + 1
    while j < ctx.chars.size && isBareKeyChar ctx.chars[j]! do
      j := j + 1
    return (sliceString ctx.chars i j, j)
  else
    errAt ctx i s!"expected key, got '{c}'"

private def parseKeyPath (ctx : LexCtx) (i : Nat) : Except String (Array String × Nat) := do
  let k0Pos := skipInlineWs ctx i
  let (first, j0) ← parseSimpleKey ctx k0Pos
  let mut keys : Array String := #[first]
  let mut j := skipInlineWs ctx j0
  while j < ctx.chars.size && ctx.chars[j]! == '.' do
    let nextPos := skipInlineWs ctx (j + 1)
    let (k, jNext) ← parseSimpleKey ctx nextPos
    keys := keys.push k
    j := skipInlineWs ctx jNext
  return (keys, j)

/-! ## Table Manipulation Helpers -/

private partial def insertKeyPath (ctx : LexCtx) (atIdx : Nat)
    (fields : Array (String × TomlVal)) (path : List String) (val : TomlVal) :
    Except String (Array (String × TomlVal)) := do
  match path with
  | [] => errAt ctx atIdx "empty key path"
  | [k] =>
    if fields.any (fun (ek, _) => ek == k) then
      errAt ctx atIdx s!"duplicate key '{k}'"
    return fields.push (k, val)
  | k :: rest =>
    match fields.findIdx? (fun (ek, _) => ek == k) with
    | none =>
      let sub ← insertKeyPath ctx atIdx #[] rest val
      return fields.push (k, .table sub false false)
    | some idx =>
      match fields[idx]!.2 with
      | .table sub explicit inline =>
        if inline then
          errAt ctx atIdx s!"cannot extend inline table '{k}'"
        let sub' ← insertKeyPath ctx atIdx sub rest val
        return fields.set! idx (k, .table sub' explicit false)
      | _ =>
        errAt ctx atIdx s!"cannot index into non-table key '{k}'"

private partial def openTableHeader (ctx : LexCtx) (atIdx : Nat)
    (fields : Array (String × TomlVal)) (path : List String) :
    Except String (Array (String × TomlVal)) := do
  match path with
  | [] => errAt ctx atIdx "empty table header"
  | [k] =>
    match fields.findIdx? (fun (ek, _) => ek == k) with
    | none =>
      return fields.push (k, .table #[] true false)
    | some idx =>
      match fields[idx]!.2 with
      | .table sub explicit inline =>
        if inline then
          errAt ctx atIdx s!"cannot reopen inline table '{k}'"
        if explicit then
          errAt ctx atIdx s!"duplicate table header '[{k}]'"
        return fields.set! idx (k, .table sub true false)
      | _ =>
        errAt ctx atIdx s!"cannot redefine key '{k}' as table"
  | k :: rest =>
    match fields.findIdx? (fun (ek, _) => ek == k) with
    | none =>
      let sub ← openTableHeader ctx atIdx #[] rest
      return fields.push (k, .table sub false false)
    | some idx =>
      match fields[idx]!.2 with
      | .table sub explicit inline =>
        if inline then
          errAt ctx atIdx s!"cannot extend inline table '{k}'"
        let sub' ← openTableHeader ctx atIdx sub rest
        return fields.set! idx (k, .table sub' explicit false)
      | .aot items =>
        if items.isEmpty then
          errAt ctx atIdx s!"empty array of tables '{k}'"
        let lastIdx := items.size - 1
        let sub' ← openTableHeader ctx atIdx items[lastIdx]! rest
        return fields.set! idx (k, .aot (items.set! lastIdx sub'))
      | _ =>
        errAt ctx atIdx s!"cannot traverse non-table key '{k}'"

private partial def openAotHeader (ctx : LexCtx) (atIdx : Nat)
    (fields : Array (String × TomlVal)) (path : List String) :
    Except String (Array (String × TomlVal)) := do
  match path with
  | [] => errAt ctx atIdx "empty array-of-tables header"
  | [k] =>
    match fields.findIdx? (fun (ek, _) => ek == k) with
    | none =>
      return fields.push (k, .aot #[#[]])
    | some idx =>
      match fields[idx]!.2 with
      | .aot items =>
        return fields.set! idx (k, .aot (items.push #[]))
      | _ =>
        errAt ctx atIdx s!"cannot redefine '{k}' as array of tables"
  | k :: rest =>
    match fields.findIdx? (fun (ek, _) => ek == k) with
    | none =>
      let sub ← openAotHeader ctx atIdx #[] rest
      return fields.push (k, .table sub false false)
    | some idx =>
      match fields[idx]!.2 with
      | .table sub explicit inline =>
        if inline then
          errAt ctx atIdx s!"cannot extend inline table '{k}'"
        let sub' ← openAotHeader ctx atIdx sub rest
        return fields.set! idx (k, .table sub' explicit false)
      | .aot items =>
        if items.isEmpty then
          errAt ctx atIdx s!"empty array of tables '{k}'"
        let lastIdx := items.size - 1
        let sub' ← openAotHeader ctx atIdx items[lastIdx]! rest
        return fields.set! idx (k, .aot (items.set! lastIdx sub'))
      | _ =>
        errAt ctx atIdx s!"cannot traverse non-table key '{k}'"

private partial def insertInHeader (ctx : LexCtx) (atIdx : Nat)
    (fields : Array (String × TomlVal)) (headerPath : List String)
    (keyPath : List String) (val : TomlVal) :
    Except String (Array (String × TomlVal)) := do
  match headerPath with
  | [] => insertKeyPath ctx atIdx fields keyPath val
  | hk :: hrest =>
    match fields.findIdx? (fun (ek, _) => ek == hk) with
    | none => errAt ctx atIdx s!"internal error: missing header '{hk}'"
    | some idx =>
      match fields[idx]!.2 with
      | .table sub explicit inline =>
        let sub' ← insertInHeader ctx atIdx sub hrest keyPath val
        return fields.set! idx (hk, .table sub' explicit inline)
      | .aot items =>
        if items.isEmpty then
          errAt ctx atIdx s!"internal error: empty array of tables '{hk}'"
        let lastIdx := items.size - 1
        let sub' ← insertInHeader ctx atIdx items[lastIdx]! hrest keyPath val
        return fields.set! idx (hk, .aot (items.set! lastIdx sub'))
      | _ =>
        errAt ctx atIdx s!"internal error: non-table header '{hk}'"

/-! ## Number & Value Parsers -/

private def parseRadixDigits (ctx : LexCtx) (atIdx : Nat) (chars : List Char) (base : Nat) :
    Except String Nat := do
  if chars.isEmpty then
    errAt ctx atIdx "empty integer literal"
  if chars.head? == some '_' || chars.getLast? == some '_' then
    errAt ctx atIdx "invalid underscore in integer literal"
  let mut prevUnderscore := false
  let mut acc : Nat := 0
  for c in chars do
    if c == '_' then
      if prevUnderscore then
        errAt ctx atIdx "double underscore in integer literal"
      prevUnderscore := true
    else
      prevUnderscore := false
      let dOpt : Option Nat :=
        if base == 16 then hexDigitVal? c
        else if base == 8 then
          if '0' <= c && c <= '7' then some (c.toNat - '0'.toNat) else none
        else if base == 2 then
          if c == '0' then some 0 else if c == '1' then some 1 else none
        else
          if '0' <= c && c <= '9' then some (c.toNat - '0'.toNat) else none
      match dOpt with
      | some d => acc := acc * base + d
      | none => errAt ctx atIdx s!"invalid digit '{c}' in integer literal"
  return acc

private def validateUnderscoresBetween (chars : Array Char) (digitPred : Char → Bool) : Bool := Id.run do
  for idx in [0:chars.size] do
    if chars[idx]! == '_' then
      if idx == 0 || idx + 1 >= chars.size then
        return false
      if !digitPred chars[idx - 1]! || !digitPred chars[idx + 1]! then
        return false
  return true

private def parseBareScalar (ctx : LexCtx) (atIdx : Nat) (raw : String) : Except String TomlVal := do
  if raw == "true" then return .bool true
  if raw == "false" then return .bool false
  if raw == "inf" || raw == "+inf" then return .floatVal (1.0 / 0.0)
  if raw == "-inf" then return .floatVal (-1.0 / 0.0)
  if raw == "nan" || raw == "+nan" || raw == "-nan" then return .floatVal (0.0 / 0.0)

  let rchars := raw.toList
  let (neg, hasSign, bodyChars) : Bool × Bool × List Char :=
    match rchars with
    | '+' :: rest => (false, true, rest)
    | '-' :: rest => (true, true, rest)
    | _ => (false, false, rchars)

  -- Hex / Octal / Binary integers (TOML v1.0 forbids +/- on 0x/0o/0b, except if unsigned)
  match bodyChars with
  | '0' :: 'x' :: hexRest | '0' :: 'X' :: hexRest =>
    if hasSign then errAt ctx atIdx "sign not allowed on hex integer"
    let n ← parseRadixDigits ctx atIdx hexRest 16
    return .int (Int.ofNat n)
  | '0' :: 'o' :: octRest | '0' :: 'O' :: octRest =>
    if hasSign then errAt ctx atIdx "sign not allowed on octal integer"
    let n ← parseRadixDigits ctx atIdx octRest 8
    return .int (Int.ofNat n)
  | '0' :: 'b' :: binRest | '0' :: 'B' :: binRest =>
    if hasSign then errAt ctx atIdx "sign not allowed on binary integer"
    let n ← parseRadixDigits ctx atIdx binRest 2
    return .int (Int.ofNat n)
  | _ => pure ()

  let bodyArr := bodyChars.toArray
  if bodyArr.isEmpty then
    errAt ctx atIdx s!"invalid value '{raw}'"
  if !validateUnderscoresBetween bodyArr Char.isDigit then
    errAt ctx atIdx s!"invalid underscore placement in '{raw}'"

  let cleanBody := String.ofList (bodyChars.filter (· != '_'))
  let isFloat := cleanBody.any (fun c => c == '.' || c == 'e' || c == 'E')
  if !isFloat then
    if !cleanBody.all Char.isDigit || cleanBody.isEmpty then
      errAt ctx atIdx s!"invalid literal '{raw}'"
    if cleanBody.length > 1 && cleanBody.startsWith "0" then
      errAt ctx atIdx s!"leading zeros are not permitted in TOML integer '{raw}'"
    match cleanBody.toNat? with
    | some n =>
      let val : Int := if neg then -(Int.ofNat n) else Int.ofNat n
      return .int val
    | none => errAt ctx atIdx s!"invalid integer '{raw}'"
  else
    -- Validate TOML float structure: integer part before `.` / `e` must be valid decimal
    let jsonNumStr := if neg then "-" ++ cleanBody else cleanBody
    -- Check that `.` (if present) has digits on both sides
    let dotParts := cleanBody.splitOn "."
    if dotParts.length > 2 then
      errAt ctx atIdx s!"invalid float '{raw}'"
    if dotParts.length == 2 then
      let beforeDot := dotParts[0]!
      let afterDotFull := dotParts[1]!
      let afterDot := ((afterDotFull.splitOn "e")[0]!.splitOn "E")[0]!
      if beforeDot.isEmpty || !beforeDot.all Char.isDigit || afterDot.isEmpty || !afterDot.all Char.isDigit then
        errAt ctx atIdx s!"invalid float '{raw}'"
      if beforeDot.length > 1 && beforeDot.startsWith "0" then
        errAt ctx atIdx s!"leading zero in float '{raw}'"
    match Lean.Json.parse jsonNumStr with
    | .ok (.num jn) => return .jsonNum jn
    | _ => errAt ctx atIdx s!"invalid float '{raw}'"

private partial def parseValue (ctx : LexCtx) (i : Nat) : Except String (TomlVal × Nat) := do
  let pos := skipInlineWs ctx i
  if pos >= ctx.chars.size then
    errAt ctx pos "expected value"
  let c := ctx.chars[pos]!
  if c == '"' then
    if hasThreeAt ctx pos '"' then
      let (s, j) ← parseMultilineBasicString ctx pos
      return (.str s, j)
    else
      let (s, j) ← parseBasicString ctx pos
      return (.str s, j)
  if c == '\'' then
    if hasThreeAt ctx pos '\'' then
      let (s, j) ← parseMultilineLiteralString ctx pos
      return (.str s, j)
    else
      let (s, j) ← parseLiteralString ctx pos
      return (.str s, j)
  if c == '[' then
    let mut items : Array TomlVal := #[]
    let mut j ← skipWsAndComments ctx (pos + 1)
    if j < ctx.chars.size && ctx.chars[j]! == ']' then
      return (.arr items, j + 1)
    while j < ctx.chars.size do
      let (v, jVal) ← parseValue ctx j
      items := items.push v
      j ← skipWsAndComments ctx jVal
      if j >= ctx.chars.size then
        errAt ctx pos "unterminated array"
      if ctx.chars[j]! == ',' then
        j ← skipWsAndComments ctx (j + 1)
        if j < ctx.chars.size && ctx.chars[j]! == ']' then
          return (.arr items, j + 1)
      else if ctx.chars[j]! == ']' then
        return (.arr items, j + 1)
      else
        errAt ctx j s!"expected ',' or ']' in array, got '{ctx.chars[j]!}'"
    errAt ctx pos "unterminated array"
  if c == '{' then
    let mut fields : Array (String × TomlVal) := #[]
    let mut j ← skipWsAndComments ctx (pos + 1)
    if j < ctx.chars.size && ctx.chars[j]! == '}' then
      return (.table fields true true, j + 1)
    while j < ctx.chars.size do
      let keyAt := j
      let (kpath, jAfterKey) ← parseKeyPath ctx j
      let jEq ← skipWsAndComments ctx jAfterKey
      if jEq >= ctx.chars.size || ctx.chars[jEq]! != '=' then
        errAt ctx jEq "expected '=' in inline table"
      let jValStart ← skipWsAndComments ctx (jEq + 1)
      let (v, jAfterVal) ← parseValue ctx jValStart
      fields ← insertKeyPath ctx keyAt fields kpath.toList v
      j ← skipWsAndComments ctx jAfterVal
      if j >= ctx.chars.size then
        errAt ctx pos "unterminated inline table"
      if ctx.chars[j]! == ',' then
        j ← skipWsAndComments ctx (j + 1)
        if j < ctx.chars.size && ctx.chars[j]! == '}' then
          return (.table fields true true, j + 1)
      else if ctx.chars[j]! == '}' then
        return (.table fields true true, j + 1)
      else
        errAt ctx j s!"expected ',' or '}' in inline table, got '{ctx.chars[j]!}'"
    errAt ctx pos "unterminated inline table"

  -- Bare token (boolean, integer, float)
  let mut j := pos
  while j < ctx.chars.size do
    let ch := ctx.chars[j]!
    if ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n' || ch == '#' || ch == ',' || ch == ']' || ch == '}' then
      break
    j := j + 1
  if j == pos then
    errAt ctx pos s!"unexpected character '{c}'"
  let raw := sliceString ctx.chars pos j
  let v ← parseBareScalar ctx pos raw
  return (v, j)

/-! ## Public Entry Points -/

/-- Parse a TOML v1.0 document into `Lean.Json`. -/
def parseToml (src : String) (path : String := "<toml>") : Except String Lean.Json := do
  let ctx := mkLexCtx src path
  let mut root : Array (String × TomlVal) := #[]
  let mut curHeader : List String := []
  let mut j ← skipWsAndComments ctx 0
  while j < ctx.chars.size do
    if ctx.chars[j]! == '[' then
      if j + 1 < ctx.chars.size && ctx.chars[j + 1]! == '[' then
        let hdrAt := j
        let (kpath, jAfterKey) ← parseKeyPath ctx (j + 2)
        let jClose := skipInlineWs ctx jAfterKey
        if jClose + 1 >= ctx.chars.size || ctx.chars[jClose]! != ']' || ctx.chars[jClose + 1]! != ']' then
          errAt ctx jClose "expected ']]' closing array-of-tables header"
        root ← openAotHeader ctx hdrAt root kpath.toList
        curHeader := kpath.toList
        j ← expectStatementEnd ctx (jClose + 2)
      else
        let hdrAt := j
        let (kpath, jAfterKey) ← parseKeyPath ctx (j + 1)
        let jClose := skipInlineWs ctx jAfterKey
        if jClose >= ctx.chars.size || ctx.chars[jClose]! != ']' then
          errAt ctx jClose "expected ']' closing table header"
        root ← openTableHeader ctx hdrAt root kpath.toList
        curHeader := kpath.toList
        j ← expectStatementEnd ctx (jClose + 1)
    else
      let kvAt := j
      let (kpath, jAfterKey) ← parseKeyPath ctx j
      let jEq := skipInlineWs ctx jAfterKey
      if jEq >= ctx.chars.size || ctx.chars[jEq]! != '=' then
        errAt ctx jEq "expected '=' after key"
      let (val, jAfterVal) ← parseValue ctx (jEq + 1)
      root ← insertInHeader ctx kvAt root curHeader kpath.toList val
      j ← expectStatementEnd ctx jAfterVal
    j ← skipWsAndComments ctx j
  return tomlValToJson (.table root true false)

/-- Read and parse a `.toml` file on disk into `Lean.Json`. -/
def parseTomlFile (path : System.FilePath) : IO (Except String Lean.Json) := do
  let raw ← IO.FS.readFile path
  pure (parseToml raw path.toString)

end LakeportCli.Toml
