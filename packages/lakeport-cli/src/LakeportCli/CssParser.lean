import Lean.Data.Json
import Std.Data.HashMap
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain

namespace LakeportCli.CssParser

/-! ## Constants -/

def tags : Array String := #[
  "div", "span", "header", "section", "main", "aside", "footer", "nav",
  "h1", "h2", "h3", "p", "button", "input", "textarea", "a"
]

def tagAny : UInt8 := 0xFF
def tagRoot : UInt8 := 0xFE
def tagHtml : UInt8 := 0xFD
def tagBody : UInt8 := 0xFC

def pseudos : Array (String × UInt8) := #[
  ("hover", 1),
  ("focus", 2),
  ("active", 4),
  ("disabled", 8),
  ("focus-visible", 2),
  ("checked", 0x80)
]

def pseudoElements : Array (String × UInt8 × UInt8) := #[
  ("before", 0x10, 0),
  ("after", 0x20, 0),
  ("marker", 0x30, 0),
  ("placeholder", 0x40, 0),
  ("selection", 0x50, 0),
  ("backdrop", 0x60, 0),
  ("first-line", 0x70, 1),
  ("first-letter", 0x70, 2),
  ("file-selector-button", 0x70, 3),
  ("view-transition", 0x70, 4),
  ("view-transition-group", 0x70, 5),
  ("view-transition-image-pair", 0x70, 6),
  ("view-transition-old", 0x70, 7),
  ("view-transition-new", 0x70, 8)
]

def unlayered : UInt16 := 0xFFFF

def nestedBlockAt : Array String := #["media", "layer", "supports", "container", "scope", "starting-style"]
def declBlockAt : Array String := #["font-face", "page", "property", "counter-style", "position-try", "font-palette-values", "view-transition", "theme"]
def featureValueBlockAt : Array String := #["stylistic", "styleset", "character-variant", "swash", "ornaments", "annotation"]

/-! ## Character, Float & Identifier Helpers -/

@[inline] private def isCssWs (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == '\x0c'

@[inline] private def isHexDigit (c : Char) : Bool :=
  (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')

private def hexVal (c : Char) : Nat :=
  if c >= '0' && c <= '9' then c.toNat - '0'.toNat
  else if c >= 'a' && c <= 'f' then c.toNat - 'a'.toNat + 10
  else if c >= 'A' && c <= 'F' then c.toNat - 'A'.toNat + 10
  else 0

@[inline] private def isAsciiAlpha (c : Char) : Bool :=
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')

@[inline] private def isAsciiDigit (c : Char) : Bool :=
  c >= '0' && c <= '9'

@[inline] private def isIdentStartChar (c : Char) : Bool :=
  isAsciiAlpha c || c == '_' || c.toNat >= 0x00A0

@[inline] private def isIdentContChar (c : Char) : Bool :=
  isIdentStartChar c || isAsciiDigit c || c == '-'

private def charsSlice (cs : Array Char) (start stop : Nat) : String := Id.run do
  let mut acc : Array Char := Array.mkEmpty (if stop > start then stop - start else 0)
  let mut i := start
  let hi := Nat.min stop cs.size
  while i < hi do
    acc := acc.push cs[i]!
    i := i + 1
  return String.ofList acc.toList

private def scanEscapeEnd (cs : Array Char) (k : Nat) : Nat := Id.run do
  let mut i := k + 1
  if i < cs.size && isHexDigit cs[i]! then
    let mut count := 0
    while i < cs.size && count < 6 && isHexDigit cs[i]! do
      i := i + 1
      count := count + 1
    if i < cs.size && isCssWs cs[i]! then i := i + 1
    return i
  return Nat.min (k + 2) cs.size

/-- Scan a CSS identifier starting at `k` in `cs`, matching
    `-?(?:[_a-zA-Z\u00a0-\uffff]|\\.)(?:[-_a-zA-Z0-9\u00a0-\uffff]|\\.)*`.
    Returns `(rawIdent, endIdx)` or `none`. -/
private def scanCssIdent (cs : Array Char) (k : Nat) : Option (String × Nat) := Id.run do
  let n := cs.size
  if k >= n then return none
  let mut i := k
  if cs[i]! == '-' then
    i := i + 1
  if i >= n then return none
  if cs[i]! == '\\' then
    if i + 1 >= n then return none
    i := scanEscapeEnd cs i
  else if isIdentStartChar cs[i]! || (i == k + 1 && cs[k]! == '-' && cs[i]! == '-') then
    i := i + 1
  else
    return none
  while i < n do
    if cs[i]! == '\\' then
      if i + 1 >= n then break
      i := scanEscapeEnd cs i
    else if isIdentContChar cs[i]! then
      i := i + 1
    else
      break
  return some (charsSlice cs k i, i)

/-- Unescape CSS backslash escapes (`\31 ` -> `'1'`, `\: ` -> `':'`), matching `lp_css.css_unescape`. -/
def cssUnescape (s : String) : String := Id.run do
  let cs := s.toList.toArray
  let n := cs.size
  let mut out : Array Char := Array.mkEmpty n
  let mut i := 0
  while i < n do
    let c := cs[i]!
    if c == '\\' && i + 1 < n then
      if isHexDigit cs[i + 1]! then
        let mut j := i + 1
        let mut v : Nat := 0
        let mut cnt := 0
        while j < n && cnt < 6 && isHexDigit cs[j]! do
          v := v * 16 + hexVal cs[j]!
          j := j + 1
          cnt := cnt + 1
        if j < n && isCssWs cs[j]! then
          j := j + 1
        out := out.push (Char.ofNat v)
        i := j
      else
        out := out.push cs[i + 1]!
        i := i + 2
    else
      out := out.push c
      i := i + 1
  return String.ofList out.toList

/-- Escape a class name as a CSS identifier, matching `lp_css.css_escape_ident`. -/
def cssEscapeIdent (s : String) : String := Id.run do
  let cs := s.toList.toArray
  let n := cs.size
  let mut out := ""
  for k in [0:n] do
    let ch := cs[k]!
    let isIdentCh := isAsciiAlpha ch || isAsciiDigit ch || ch == '_' || ch == '-' || ch.toNat >= 0x00A0
    let leadDigit := k == 0 && isAsciiDigit ch
    let dashDigit := k == 1 && isAsciiDigit ch && cs[0]! == '-'
    if isIdentCh && !leadDigit && !dashDigit then
      out := out.push ch
    else if leadDigit then
      out := out ++ s!"\\3{ch} "
    else
      out := out.push '\\' |>.push ch
  return out

/-- Collapse ASCII whitespace runs to single spaces and trim ends (`' '.join(s.split())`). -/
private def collapseWs (s : String) : String := Id.run do
  let cs := s.toList.toArray
  let n := cs.size
  let mut words : Array String := #[]
  let mut i := 0
  while i < n do
    while i < n && isCssWs cs[i]! do
      i := i + 1
    if i >= n then break
    let st := i
    while i < n && !isCssWs cs[i]! do
      i := i + 1
    words := words.push (charsSlice cs st i)
  return " ".intercalate words.toList

/-- Normalize value trivia without turning comments into whitespace tokens.
    Structural callers retain their legacy comment-as-space normalization explicitly.
    This is escape-aware whitespace cleanup, not a complete CSS tokenizer. -/
private def cleanDeclValue (raw : String) (preserveComments : Bool := true) : String := Id.run do
  let cs := raw.toList.toArray
  let n := cs.size
  let mut out : Array Char := Array.mkEmpty n
  let mut i := 0
  let mut pendingSpace := false
  while i < n do
    let c := cs[i]!
    if isCssWs c then
      pendingSpace := true
      i := i + 1
    else if c == '/' && i + 1 < n && cs[i + 1]! == '*' then
      i := i + 2
      while i + 1 < n && !(cs[i]! == '*' && cs[i + 1]! == '/') do
        i := i + 1
      i := if i + 1 < n then i + 2 else n
      if preserveComments then
        if pendingSpace && !out.isEmpty then out := out.push ' '
        pendingSpace := false
        out := out ++ #['/', '*', '*', '/']
      else
        pendingSpace := true
    else
      if pendingSpace && !out.isEmpty then out := out.push ' '
      pendingSpace := false
      if c == '\"' || c == '\'' then
        out := out.push c
        i := i + 1
        while i < n && cs[i]! != c do
          if cs[i]! == '\\' && i + 1 < n then
            out := out.push cs[i]! |>.push cs[i + 1]!
            i := i + 2
          else
            out := out.push cs[i]!
            i := i + 1
        if i < n then
          out := out.push cs[i]!
          i := i + 1
      else if c == '\\' then
        let mut e := scanEscapeEnd cs i
        -- A CRLF escape terminator is one newline, not extra separator trivia.
        if e > i + 2 && e < n && cs[e - 1]! == '\r' && cs[e]! == '\n' then
          e := e + 1
        while i < e do
          out := out.push cs[i]!
          i := i + 1
      else
        out := out.push c
        i := i + 1
  return String.ofList out.toList

/-- Parse a decimal CSS number `-?[0-9]*\.?[0-9]+` into `Float`. -/
def parseCssFloat? (raw : String) : Option Float := Id.run do
  let s := strTrim raw
  if s.isEmpty then return none
  let cs := s.toList.toArray
  let n := cs.size
  let mut i := 0
  let mut neg := false
  if cs[i]! == '-' then
    neg := true
    i := i + 1
  else if cs[i]! == '+' then
    i := i + 1
  let mut digits : Nat := 0
  let mut countDigits : Nat := 0
  while i < n && isAsciiDigit cs[i]! do
    digits := digits * 10 + (cs[i]!.toNat - '0'.toNat)
    countDigits := countDigits + 1
    i := i + 1
  let mut fracScale : Nat := 1
  if i < n && cs[i]! == '.' then
    i := i + 1
    let mut fracCount := 0
    while i < n && isAsciiDigit cs[i]! do
      digits := digits * 10 + (cs[i]!.toNat - '0'.toNat)
      fracScale := fracScale * 10
      fracCount := fracCount + 1
      countDigits := countDigits + 1
      i := i + 1
    if fracCount == 0 then return none
  if countDigits == 0 || i != n then return none
  let v := Float.ofNat digits / Float.ofNat fracScale
  return some (if neg then -v else v)

/-- Split `s` on top-level `sep` outside quotes, `()`, and `[]`, trimming each part. -/
def splitTop (s : String) (sep : Char := ',') : Array String := Id.run do
  let cs := s.toList.toArray
  let n := cs.size
  let mut parts : Array String := #[]
  let mut cur : Array Char := #[]
  let mut depth : Int := 0
  let mut k := 0
  while k < n do
    let c := cs[k]!
    if c == '"' || c == '\'' then
      cur := cur.push c
      let mut e := k + 1
      while e < n && cs[e]! != c do
        if cs[e]! == '\\' && e + 1 < n then
          cur := cur.push cs[e]!
          cur := cur.push cs[e + 1]!
          e := e + 2
        else
          cur := cur.push cs[e]!
          e := e + 1
      if e < n then
        cur := cur.push cs[e]!
        k := e + 1
      else
        k := n
    else if c == '\\' then
      let e := scanEscapeEnd cs k
      for j in [k:e] do cur := cur.push cs[j]!
      k := e
    else
      if c == '(' || c == '[' then
        depth := depth + 1
      else if c == ')' || c == ']' then
        depth := depth - 1
      if c == sep && depth == 0 then
        parts := parts.push (strTrim (String.ofList cur.toList))
        cur := #[]
      else
        cur := cur.push c
      k := k + 1
  parts := parts.push (strTrim (String.ofList cur.toList))
  return parts

/-! ## Line / Column Indexing & Recursive-Descent CSS Parser -/

private structure LineIndex where
  starts : Array Nat

private def mkLineIndex (cs : Array Char) : LineIndex := Id.run do
  let mut starts : Array Nat := #[0]
  for i in [0:cs.size] do
    if cs[i]! == '\n' then
      starts := starts.push (i + 1)
  return { starts }

private def posAt (idx : LineIndex) (offset : Nat) : Nat × Nat := Id.run do
  let starts := idx.starts
  let mut lo := 0
  let mut hi := starts.size
  while lo < hi do
    let mid := (lo + hi) / 2
    if starts[mid]! <= offset then
      lo := mid + 1
    else
      hi := mid
  let ln := if lo == 0 then 0 else lo - 1
  let lineStart := starts[ln]!
  return (ln + 1, offset - lineStart + 1)

private structure ParseState where
  cs : Array Char
  path : String
  lines : LineIndex
  i : Nat := 0

private abbrev ParseM (α : Type) := StateT ParseState (Except CliError) α

private def failAt (off : Nat) (msg : String) : ParseM α := do
  let st ← get
  let (l, c) := posAt st.lines off
  throw (.cssError st.path l c msg)

private def findCommentEnd (cs : Array Char) (fromIdx : Nat) : Option Nat := Id.run do
  let n := cs.size
  let mut k := fromIdx
  while k + 1 < n do
    if cs[k]! == '*' && cs[k + 1]! == '/' then
      return some k
    k := k + 1
  return none

private def skipWsAndComments : ParseM Unit := do
  let st ← get
  let cs := st.cs
  let n := cs.size
  let mut i := st.i
  while i < n do
    let c := cs[i]!
    if isCssWs c then
      i := i + 1
    else if c == '/' && i + 1 < n && cs[i + 1]! == '*' then
      match findCommentEnd cs (i + 2) with
      | some k => i := k + 2
      | none =>
        set { st with i }
        failAt i "unterminated comment"
    else
      break
  set { st with i }

private def readUntil (stops : List Char) : ParseM String := do
  let st ← get
  let cs := st.cs
  let n := cs.size
  let start := st.i
  let mut i := st.i
  let mut depth : Int := 0
  while i < n do
    let c := cs[i]!
    if c == '"' || c == '\'' then
      let mut k := i + 1
      while k < n && cs[k]! != c do
        k := k + (if cs[k]! == '\\' then 2 else 1)
      if k >= n then
        set { st with i }
        failAt i "unterminated string"
      i := k + 1
    else if c == '/' && i + 1 < n && cs[i + 1]! == '*' then
      match findCommentEnd cs (i + 2) with
      | some k => i := k + 2
      | none =>
        set { st with i }
        failAt i "unterminated comment"
    else if c == '\\' then
      i := scanEscapeEnd cs i
    else
      if c == '(' || c == '[' then
        depth := depth + 1
        i := i + 1
      else if c == ')' || c == ']' then
        depth := depth - 1
        i := i + 1
      else if depth == 0 && stops.contains c then
        break
      else
        i := i + 1
  set { st with i }
  return charsSlice cs start i

private def readBlockRaw : ParseM String := do
  let st ← get
  let cs := st.cs
  let n := cs.size
  let start := st.i
  let mut i := st.i
  let mut depth : Int := 0
  while i < n do
    let c := cs[i]!
    if c == '"' || c == '\'' then
      let mut k := i + 1
      while k < n && cs[k]! != c do
        k := k + (if cs[k]! == '\\' then 2 else 1)
      if k >= n then
        set { st with i }
        failAt i "unterminated string"
      i := k + 1
    else if c == '/' && i + 1 < n && cs[i + 1]! == '*' then
      match findCommentEnd cs (i + 2) with
      | some k => i := k + 2
      | none =>
        set { st with i }
        failAt i "unterminated comment"
    else if c == '{' then
      depth := depth + 1
      i := i + 1
    else if c == '}' then
      depth := depth - 1
      i := i + 1
      if depth == 0 then
        set { st with i }
        return charsSlice cs start i
    else
      i := i + 1
  set { st with i }
  failAt start "unclosed block"

/-- Extract trailing `!important` (case-insensitive); returns `Except String (String × Bool)`. -/
private def splitImportant (val : String) : Except String (String × Bool) := Id.run do
  let cs := val.toList.toArray
  let n := cs.size
  -- Find last top-level `!` outside quotes/parens
  let mut lastBang : Option Nat := none
  let mut depth : Int := 0
  let mut i := 0
  while i < n do
    let c := cs[i]!
    if c == '"' || c == '\'' then
      i := i + 1
      while i < n && cs[i]! != c do
        i := i + (if cs[i]! == '\\' then 2 else 1)
      if i < n then i := i + 1
    else if c == '\\' then
      i := scanEscapeEnd cs i
    else
      if c == '(' || c == '[' then depth := depth + 1
      else if c == ')' || c == ']' then depth := depth - 1
      else if c == '!' && depth == 0 then lastBang := some i
      i := i + 1
  match lastBang with
  | none => return .ok (val, false)
  | some bIdx =>
    let mut first := bIdx + 1
    let mut last := n
    while first < last do
      if isCssWs cs[first]! then first := first + 1
      else if first + 3 < last && charsSlice cs first (first + 4) == "/**/" then first := first + 4
      else break
    while last > first do
      if isCssWs cs[last - 1]! then last := last - 1
      else if last >= first + 4 && charsSlice cs (last - 4) last == "/**/" then last := last - 4
      else break
    let tail := charsSlice cs first last
    if tail.toLower == "important" then
      return .ok (cleanDeclValue (charsSlice cs 0 bIdx), true)
    else
      return .error s!"invalid !{tail} modifier (expected !important)"

private def parseDecls (preserveCase : Bool := false) : ParseM (Array CssDecl) := do
  let mut out : Array CssDecl := #[]
  while true do
    skipWsAndComments
    let st ← get
    let cs := st.cs
    let n := cs.size
    if st.i >= n then
      failAt st.i "missing }"
    if cs[st.i]! == '}' then
      set { st with i := st.i + 1 }
      return out
    if cs[st.i]! == ';' then
      set { st with i := st.i + 1 }
      continue
    let atOff := st.i
    let rawProp ← readUntil [':', ';', '{', '}']
    let prop0 := strTrim rawProp
    let st2 ← get
    if st2.i >= n || cs[st2.i]! != ':' then
      if st2.i < n && cs[st2.i]! == '{' then
        failAt atOff s!"nested rules are not supported in .css v1 (flatten '{strTake prop0 40}')"
      failAt atOff "expected property: value"
    set { st2 with i := st2.i + 1 }
    let rawVal ← readUntil [';', '{', '}']
    let st3 ← get
    if st3.i < n && cs[st3.i]! == '{' then
      failAt atOff "nested rules are not supported in .css v1"
    let cleaned := cleanDeclValue rawVal
    let (finalVal, imp) ← match splitImportant cleaned with
      | .ok pair => pure pair
      | .error msg => failAt atOff msg
    let prop :=
      if preserveCase then cssUnescape prop0
      else if prop0.startsWith "--" then prop0
      else prop0.toLower
    if prop.isEmpty then
      failAt atOff "empty property name"
    let (l, c) := posAt st3.lines atOff
    out := out.push { prop, value := finalVal, important := imp, line := l, col := c }
  return out

private def scanAtName (cs : Array Char) (atIdx : Nat) : Option (String × Nat) := Id.run do
  let n := cs.size
  if atIdx + 1 >= n || cs[atIdx]! != '@' then return none
  let mut i := atIdx + 1
  if cs[i]! == '-' then
    i := i + 1
  if i >= n || !isAsciiAlpha cs[i]! then return none
  i := i + 1
  while i < n && (isAsciiAlpha cs[i]! || isAsciiDigit cs[i]! || cs[i]! == '-') do
    i := i + 1
  return some ((charsSlice cs (atIdx + 1) i).toLower, i)


private def replaceAmpersand (replacement child : String) : String × Bool := Id.run do
  let cs := child.toList.toArray
  let mut out := ""
  let mut i := 0
  let mut found := false
  let mut brackets : Nat := 0
  while i < cs.size do
    let c := cs[i]!
    if c == '\\' && i + 1 < cs.size then
      out := out.push c |>.push cs[i + 1]!
      i := i + 2
    else if c == '"' || c == '\'' then
      out := out.push c
      i := i + 1
      while i < cs.size do
        let q := cs[i]!
        out := out.push q
        i := i + 1
        if q == '\\' && i < cs.size then
          out := out.push cs[i]!
          i := i + 1
        else if q == c then break
    else
      if c == '[' then brackets := brackets + 1
      else if c == ']' && brackets > 0 then brackets := brackets - 1
      if c == '&' && brackets == 0 then
        out := out ++ replacement
        found := true
      else out := out.push c
      i := i + 1
  return (out, found)

/-- CSS nesting substitutes the parent selector with `:is()` for selector lists,
    retaining the maximum parent specificity. Escapes, strings and attributes are opaque. -/
private def nestSelector (parent child : String) : String :=
  let complex := [',', ' ', '\t', '\n', '>', '+', '~'].any fun sep => (splitTop parent sep).size > 1
  let p := if complex then ":is(" ++ parent ++ ")" else parent
  let (out, found) := replaceAmpersand p child
  if found then out else p ++ " " ++ out

private def nestedSelectorList (parent child : String) : String :=
  ", ".intercalate ((splitTop child ',').map (nestSelector parent)).toList

private def isCssIdentChar (c : Char) : Bool :=
  isAsciiAlpha c || isAsciiDigit c || c == '-' || c == '_' || c.toNat >= 0x80

/-- True if `sel` contains a `:scope` pseudo-class or `&` nesting selector outside strings/attributes. -/
private def selectorHasScopeOrAmp (sel : String) : Bool := Id.run do
  let cs := sel.toList.toArray
  let n := cs.size
  let mut i := 0
  let mut brackets : Nat := 0
  while i < n do
    let c := cs[i]!
    if c == '\\' then
      i := scanEscapeEnd cs i
    else if c == '"' || c == '\'' then
      i := i + 1
      while i < n && cs[i]! != c do
        i := if cs[i]! == '\\' then scanEscapeEnd cs i else i + 1
      if i < n then i := i + 1
    else
      if c == '[' then brackets := brackets + 1
      else if c == ']' && brackets > 0 then brackets := brackets - 1
      else if brackets == 0 then
        if c == '&' then return true
        if c == ':' && !(i > 0 && cs[i - 1]! == ':') && !(i + 1 < n && cs[i + 1]! == ':') then
          if i + 6 <= n then
            let word := (charsSlice cs (i + 1) (i + 6)).toLower
            if word == "scope" && (i + 6 == n || !isCssIdentChar cs[i + 6]!) then
              return true
      i := i + 1
  return false

/-- Rewrite a single selector inside `@scope` per CSS Cascade Level 6 §2.5.3:
    - Leading combinator (`>`, `+`, `~`) -> `:where(:scope) <sel>` (with `&` -> `:where(:scope)`)
    - Explicit `:scope` or `&` -> replace `&` with `:where(:scope)` (no implicit descendant prefix)
    - Otherwise -> `:where(:scope) <sel>` (0-specificity descendant scoping). -/
private def scopeRewriteSingleSelector (raw : String) : String :=
  let s := strTrim raw
  if s.isEmpty then s
  else
    let (replaced, _) := replaceAmpersand ":where(:scope)" s
    if s.startsWith ">" || s.startsWith "+" || s.startsWith "~" then
      ":where(:scope) " ++ replaced
    else if selectorHasScopeOrAmp s then
      replaced
    else
      ":where(:scope) " ++ replaced

private def scopeRewriteDirectHead (rawSel : String) : String :=
  let parts := splitTop rawSel ','
  let needsRewrite := parts.any fun p =>
    let t := strTrim p
    t.startsWith ">" || t.startsWith "+" || t.startsWith "~" || (replaceAmpersand "" t).2
  if !needsRewrite then rawSel
  else ", ".intercalate (parts.map scopeRewriteSingleSelector).toList

mutual

private partial def parseRules (top : Bool) : ParseM (Array CssNode) := do
  let mut out : Array CssNode := #[]
  while true do
    skipWsAndComments
    let st ← get
    let cs := st.cs
    let n := cs.size
    if st.i >= n then
      if !top then
        failAt st.i "missing }"
      return out
    if cs[st.i]! == '}' then
      if top then
        failAt st.i "unexpected }"
      return out
    if cs[st.i]! == '@' then
      out := out.push (← parseAt)
    else
      out := out ++ (← parseStyle)
  return out

private partial def parseAt : ParseM CssNode := do
  let st ← get
  let cs := st.cs
  let n := cs.size
  let atOff := st.i
  let (name, afterName) ← match scanAtName cs atOff with
    | some pair => pure pair
    | none => failAt atOff "bad at-rule"
  set { st with i := afterName }
  let rawPrelude ← readUntil ['{', ';', '}']
  let prel := strTrim rawPrelude
  let st2 ← get
  let (l, c) := posAt st2.lines atOff
  if st2.i >= n || cs[st2.i]! == '}' then
    failAt atOff s!"@{name} is not terminated"
  if cs[st2.i]! == ';' then
    set { st2 with i := st2.i + 1 }
    return .atRule name prel none none none l c
  if name == "scope" then
    set { st2 with i := st2.i + 1 }
    let kids ← parseScopeBody l c
    return .atRule name prel (some kids) none none l c
  if name == "font-feature-values" || nestedBlockAt.contains name then
    set { st2 with i := st2.i + 1 }
    let kids ← parseRules false
    let st3 ← get
    set { st3 with i := st3.i + 1 }
    return .atRule name prel (some kids) none none l c
  if featureValueBlockAt.contains name then
    set { st2 with i := st2.i + 1 }
    let decls ← parseDecls true
    return .atRule name prel none (some decls) none l c
  if declBlockAt.contains name then
    set { st2 with i := st2.i + 1 }
    let decls ← parseDecls
    return .atRule name prel none (some decls) none l c
  let raw ← readBlockRaw
  return .atRule name prel none none (some raw) l c

private partial def parseScopeBody (line col : Nat) : ParseM (Array CssNode) := do
  let mut out : Array CssNode := #[]
  let mut decls : Array CssDecl := #[]
  while true do
    skipWsAndComments
    let st ← get
    let n := st.cs.size
    if st.i >= n then failAt st.i "missing }"
    if st.cs[st.i]! == '}' then
      set { st with i := st.i + 1 }
      if !decls.isEmpty then out := out.push (.style ":where(:scope)" decls line col)
      return out
    if st.cs[st.i]! == ';' then
      set { st with i := st.i + 1 }
      continue
    let off := st.i
    let (l, c) := posAt st.lines off
    if st.cs[off]! == '@' then
      if !decls.isEmpty then out := out.push (.style ":where(:scope)" decls line col)
      decls := #[]
      let some (name, afterName) := scanAtName st.cs off
        | failAt off "bad nested at-rule"
      if nestedBlockAt.contains name then
        set { st with i := afterName }
        let prel ← readUntil ['{', ';', '}']
        let st2 ← get
        if st2.i < n && st2.cs[st2.i]! == ';' then
          set { st2 with i := st2.i + 1 }
          out := out.push (.atRule name (strTrim prel) none none none l c)
        else if st2.i < n && st2.cs[st2.i]! == '{' then
          set { st2 with i := st2.i + 1 }
          let kids ← parseScopeBody l c
          out := out.push (.atRule name (strTrim prel) (some kids) none none l c)
        else
          failAt off s!"@{name} is not terminated"
      else
        out := out.push (← parseAt)
      continue
    let head ← readUntil ['{', ';', '}']
    let st2 ← get
    if st2.i < n && st2.cs[st2.i]! == '{' then
      if !decls.isEmpty then out := out.push (.style ":where(:scope)" decls line col)
      decls := #[]
      set { st2 with i := st2.i + 1 }
      let childSel := scopeRewriteDirectHead (cleanDeclValue head false)
      out := out ++ (← parseStyleBody childSel l c)
    else
      set st
      let propRaw ← readUntil [':', ';', '{', '}']
      let st3 ← get
      if st3.i >= n || st3.cs[st3.i]! != ':' then failAt off "expected property: value"
      set { st3 with i := st3.i + 1 }
      let rawVal ← readUntil [';', '{', '}']
      let (value, important) ← match splitImportant (cleanDeclValue rawVal) with
        | .ok v => pure v
        | .error msg => failAt off msg
      let prop0 := cleanDeclValue propRaw false
      if prop0.isEmpty then failAt off "empty property name"
      let prop := if prop0.startsWith "--" then prop0 else prop0.toLower
      decls := decls.push { prop, value, important, line := l, col := c }
  return out

private partial def parseStyle : ParseM (Array CssNode) := do
  let st ← get
  let atOff := st.i
  let rawSel ← readUntil ['{', ';', '}']
  let st2 ← get
  if st2.i >= st2.cs.size || st2.cs[st2.i]! != '{' then
    failAt atOff s!"expected \{ after selector '{strTake (strTrim rawSel) 60}'"
  set { st2 with i := st2.i + 1 }
  let (l, c) := posAt st2.lines atOff
  parseStyleBody (cleanDeclValue rawSel false) l c

/-- Lower nested declarations and conditional rules into existing flat AST nodes,
    flushing declarations around children to preserve cascade source order. -/
private partial def parseStyleBody (sel : String) (line col : Nat) : ParseM (Array CssNode) := do
  let mut out : Array CssNode := #[]
  let mut decls : Array CssDecl := #[]
  while true do
    skipWsAndComments
    let st ← get
    let n := st.cs.size
    if st.i >= n then failAt st.i "missing }"
    if st.cs[st.i]! == '}' then
      set { st with i := st.i + 1 }
      if !decls.isEmpty then out := out.push (.style sel decls line col)
      -- Empty rules still supply the compile-time class inventory.
      if out.isEmpty then out := out.push (.style sel #[] line col)
      return out
    if st.cs[st.i]! == ';' then
      set { st with i := st.i + 1 }
      continue
    let off := st.i
    let (l, c) := posAt st.lines off
    if st.cs[off]! == '@' then
      if !decls.isEmpty then out := out.push (.style sel decls line col)
      decls := #[]
      let some (name, afterName) := scanAtName st.cs off
        | failAt off "bad nested at-rule"
      if nestedBlockAt.contains name then
        set { st with i := afterName }
        let prel ← readUntil ['{', ';', '}']
        let st2 ← get
        if st2.i >= n || st2.cs[st2.i]! != '{' then
          failAt off "expected block after nested conditional rule"
        set { st2 with i := st2.i + 1 }
        if name == "scope" then
          let complex := [',', ' ', '\t', '\n', '>', '+', '~'].any fun sep => (splitTop sel sep).size > 1
          let p := if complex then ":is(" ++ sel ++ ")" else sel
          let (rewrittenPrel, _) := replaceAmpersand p (strTrim prel)
          let kids ← parseScopeBody l c
          out := out.push (.atRule name rewrittenPrel (some kids) none none l c)
        else
          let kids ← parseStyleBody sel line col
          out := out.push (.atRule name (strTrim prel) (some kids) none none l c)
      else
        out := out.push (← parseAt)
      continue
    -- A top-level opening brace identifies a nested selector; colons inside
    -- selectors are deliberately not treated as declaration delimiters yet.
    let head ← readUntil ['{', ';', '}']
    let st2 ← get
    if st2.i < n && st2.cs[st2.i]! == '{' then
      if !decls.isEmpty then out := out.push (.style sel decls line col)
      decls := #[]
      set { st2 with i := st2.i + 1 }
      out := out ++ (← parseStyleBody (nestedSelectorList sel (cleanDeclValue head false)) l c)
    else
      -- Rewind and use the declaration parser's normalization and diagnostics.
      set st
      let propRaw ← readUntil [':', ';', '{', '}']
      let st3 ← get
      if st3.i >= n || st3.cs[st3.i]! != ':' then failAt off "expected property: value"
      set { st3 with i := st3.i + 1 }
      let rawVal ← readUntil [';', '{', '}']
      let (value, important) ← match splitImportant (cleanDeclValue rawVal) with
        | .ok v => pure v
        | .error msg => failAt off msg
      let prop0 := cleanDeclValue propRaw false
      if prop0.isEmpty then failAt off "empty property name"
      let prop := if prop0.startsWith "--" then prop0 else prop0.toLower
      decls := decls.push { prop, value, important, line := l, col := c }
  return out

end

/-- Parse CSS source text into a `CssNode` syntax tree with 1-based line/column diagnostics. -/
def parseCss (src : String) (path : String := "<css>") : Except CliError (Array CssNode) := do
  let cs := src.toList.toArray
  let st : ParseState := { cs, path, lines := mkLineIndex cs, i := 0 }
  let (nodes, _) ← (parseRules true).run st
  return nodes

/-! ## Local Module Scoping -/

/-- First 6 hex characters of `SHA-256(canonical)`, matching `lp_css.hash6`. -/
def hash6 (canonical : String) : String :=
  strTake (Ffi.sha256Str canonical) 6

/-- Convert relative module path (without `.css`) to `[A-Za-z0-9_]` prefix (`/` and non-ident -> `_`). -/
def modulePrefix (relNoExt : String) : String := Id.run do
  let cs := relNoExt.toList.toArray
  let mut out : Array Char := Array.mkEmpty cs.size
  for c in cs do
    if isAsciiAlpha c || isAsciiDigit c || c == '_' then
      out := out.push c
    else
      out := out.push '_'
  return String.ofList out.toList

private def stripCssExt (s : String) : String :=
  if s.endsWith ".css" then strTake s (s.length - 4) else s

/-- Deterministic scoped class helper `<Prefix>_<cls>_<h6>` over `(relPosix, cls)`. -/
def scopeHash (relPosix : String) (cls : String) : String :=
  let noExt :=
    if relPosix.endsWith ".module.css" then strTake relPosix (relPosix.length - 11)
    else if relPosix.endsWith ".css" then strTake relPosix (relPosix.length - 4)
    else relPosix
  let pref := modulePrefix noExt
  let h6 := strTake (Ffi.sha256Str s!"{relPosix}\x00{cls}") 6
  s!"{pref}_{cls}_{h6}"

private def startsWithAt (cs : Array Char) (k : Nat) (pat : Array Char) : Bool := Id.run do
  if k + pat.size > cs.size then return false
  for j in [0:pat.size] do
    if cs[k + j]! != pat[j]! then return false
  return true

private def globalParenPat : Array Char := ":global(".toList.toArray
private def globalBarePat : Array Char := ":global".toList.toArray
private def localParenPat : Array Char := ":local(".toList.toArray
private def localBarePat : Array Char := ":local".toList.toArray

/-- Core selector scoper supporting `:global(...)`, `:global .foo`, `:local(...)`, strings, `[attr=...]`,
    and `.cls` rewriting while recording discovered local class names in first-seen order. -/
private partial def scopeSelectorCore (sel : String) (rename? : String → Option String) : String × Array String := Id.run do
  let cs := sel.toList.toArray
  let n := cs.size
  let mut out := ""
  let mut names : Array String := #[]
  let mut k := 0
  let mut globalMode := false
  while k < n do
    let c := cs[k]!
    if c == '\\' then
      let e := scanEscapeEnd cs k
      out := out ++ charsSlice cs k e
      k := e
      continue
    -- Quoted strings
    if c == '"' || c == '\'' then
      let mut e := k + 1
      while e < n && cs[e]! != c do
        e := e + (if cs[e]! == '\\' then 2 else 1)
      let stop := Nat.min (e + 1) n
      out := out ++ charsSlice cs k stop
      k := stop
      continue
    -- Attribute selector `[...]` (respecting nested quotes)
    if c == '[' then
      let mut e := k + 1
      while e < n && cs[e]! != ']' do
        if cs[e]! == '"' || cs[e]! == '\'' then
          let q := cs[e]!
          e := e + 1
          while e < n && cs[e]! != q do
            e := e + (if cs[e]! == '\\' then 2 else 1)
          if e < n then e := e + 1
        else
          e := e + 1
      let stop := Nat.min (e + 1) n
      out := out ++ charsSlice cs k stop
      k := stop
      continue
    -- `:global(...)`
    if startsWithAt cs k globalParenPat then
      let innerStart := k + globalParenPat.size
      let mut depth : Nat := 1
      let mut e := innerStart
      while e < n && depth > 0 do
        if cs[e]! == '(' then depth := depth + 1
        else if cs[e]! == ')' then depth := depth - 1
        e := e + 1
      let innerEnd := if depth == 0 then e - 1 else n
      out := out ++ charsSlice cs innerStart innerEnd
      k := e
      continue
    -- `:global <ws>` mode switch (until top-level `,` or `:local`)
    if startsWithAt cs k globalBarePat then
      let after := k + globalBarePat.size
      if after < n && isCssWs cs[after]! then
        let mut e := after
        while e < n && isCssWs cs[e]! do
          e := e + 1
        globalMode := true
        k := e
        continue
    -- `:local(...)`
    if startsWithAt cs k localParenPat then
      let innerStart := k + localParenPat.size
      let mut depth : Nat := 1
      let mut e := innerStart
      while e < n && depth > 0 do
        if cs[e]! == '(' then depth := depth + 1
        else if cs[e]! == ')' then depth := depth - 1
        e := e + 1
      let innerEnd := if depth == 0 then e - 1 else n
      let (subOut, subNames) := scopeSelectorCore (charsSlice cs innerStart innerEnd) rename?
      out := out ++ subOut
      names := names ++ subNames
      k := e
      continue
    -- `:local <ws>` mode switch
    if startsWithAt cs k localBarePat then
      let after := k + localBarePat.size
      if after < n && isCssWs cs[after]! then
        let mut e := after
        while e < n && isCssWs cs[e]! do
          e := e + 1
        globalMode := false
        k := e
        continue
    if c == ',' then
      globalMode := false
      out := out.push ','
      k := k + 1
      continue
    if c == '.' && !globalMode then
      if let some (rawIdent, endIdx) := scanCssIdent cs (k + 1) then
        let unescaped := cssUnescape rawIdent
        names := names.push unescaped
        match rename? unescaped with
        | some mapped => out := out ++ "." ++ cssEscapeIdent mapped
        | none => out := out ++ "." ++ rawIdent
        k := endIdx
        continue
    out := out.push c
    k := k + 1
  return (out, names)

/-- Scope `.cls` selectors using explicit `(localName, scopedName)` mapping, handling `:global(...)`,
    `:global .foo`, strings, and `[attr=...]`. -/
def scopeSelector (sel : String) (mapping : Array (String × String)) : String :=
  (scopeSelectorCore sel fun name =>
    (mapping.find? fun (k, _) => k == name).map Prod.snd).1

/-! ## Complex Selectors, W3C Specificity, & Native Right-to-Left Chains -/

private structure ParsedAttr where
  name : String
  op : String
  val : Option String
  flag : Option String
  deriving Inhabited

private structure ParsedCompound where
  tag : Option String := none
  classes : Array String := #[]
  ids : Array String := #[]
  attrs : Array ParsedAttr := #[]
  pseudos : Array (String × Option String) := #[]
  pelements : Array (String × Option String) := #[]
  deriving Inhabited

private def parseAttrBody (body : String) : Except String ParsedAttr := Id.run do
  let b := strTrim body
  let cs := b.toList.toArray
  let n := cs.size
  let some (rawName, afterName) := scanCssIdent cs 0
    | return .error s!"bad attribute selector '{b}'"
  let mut i := afterName
  while i < n && isCssWs cs[i]! do i := i + 1
  if i >= n then
    return .ok { name := rawName, op := "exists", val := none, flag := none }
  -- Operator: `=` or `[~|^$*]=`
  let opStart := i
  if cs[i]! == '=' then
    i := i + 1
  else if (cs[i]! == '~' || cs[i]! == '|' || cs[i]! == '^' || cs[i]! == '$' || cs[i]! == '*') &&
          i + 1 < n && cs[i + 1]! == '=' then
    i := i + 2
  else
    return .error s!"bad attribute selector '{b}'"
  let op := charsSlice cs opStart i
  while i < n && isCssWs cs[i]! do i := i + 1
  if i >= n then
    return .error s!"bad attribute selector '{b}'"
  let mut val : String := ""
  if cs[i]! == '"' || cs[i]! == '\'' then
    let q := cs[i]!
    let vStart := i + 1
    let mut e := vStart
    while e < n && cs[e]! != q do
      e := e + (if cs[e]! == '\\' then 2 else 1)
    if e >= n then
      return .error s!"bad attribute selector '{b}'"
    val := charsSlice cs vStart e
    i := e + 1
  else
    let some (idVal, afterVal) := scanCssIdent cs i
      | return .error s!"bad attribute selector '{b}'"
    val := idVal
    i := afterVal
  while i < n && isCssWs cs[i]! do i := i + 1
  let mut flag : Option String := none
  if i < n then
    if (cs[i]! == 'i' || cs[i]! == 'I' || cs[i]! == 's' || cs[i]! == 'S') && i + 1 == n then
      flag := some (String.ofList [cs[i]!.toLower])
      i := i + 1
    else
      return .error s!"bad attribute selector '{b}'"
  return .ok { name := rawName, op, val := some val, flag }

private def parseDirIdent (raw : String) : Except String UInt8 := do
  let trimmed := strTrim raw
  let cs := trimmed.toList.toArray
  if cs.isEmpty then throw "empty :dir() argument"
  let some (ident, endIdx) := scanCssIdent cs 0
    | throw s!"invalid :dir() argument '{raw}'"
  if endIdx != cs.size then throw s!"invalid :dir() argument '{raw}'"
  let unescaped := cssUnescape ident
  let low := String.ofList (unescaped.toList.map fun c => if c >= 'A' && c <= 'Z' then Char.ofNat (c.toNat + 32) else c)
  if low == "ltr" then return 5
  else if low == "rtl" then return 6
  else return 7

private def isVtFunctionalPseudo (pName : String) : Bool :=
  pName == "view-transition-group" ||
  pName == "view-transition-image-pair" ||
  pName == "view-transition-old" ||
  pName == "view-transition-new"

private def isForbiddenCssWideIdent (s : String) : Bool :=
  let low := s.toLower
  low == "initial" || low == "inherit" || low == "unset" ||
  low == "revert" || low == "revert-layer" || low == "default"

/-- Parse `<pt-name-and-class-selector> | *` for functional `::view-transition-*()` pseudo-elements.
    Returns `(nameOpt, classes)` where `nameOpt = none` means wildcard `*` or class-only `.cls`. -/
private def parseVtPseudoArg (raw : String) : Except String (Option String × Array String) := do
  let s := strTrim raw
  let cs := s.toList.toArray
  let n := cs.size
  if n == 0 then throw "empty view-transition selector argument"
  let mut i : Nat := 0
  let mut nameOpt : Option String := none
  let mut classes : Array String := #[]
  let mut hadStar : Bool := false
  if cs[0]! == '*' then
    hadStar := true
    i := 1
  else if cs[0]! != '.' then
    let some (rawIdent, afterIdent) := scanCssIdent cs 0
      | throw s!"invalid view-transition selector argument '{raw}'"
    let ident := cssUnescape rawIdent
    if ident.isEmpty || isForbiddenCssWideIdent ident then
      throw s!"invalid view-transition name '{ident}'"
    nameOpt := some ident
    i := afterIdent
  while i < n do
    if cs[i]! != '.' then
      throw s!"invalid view-transition selector argument '{raw}'"
    let some (rawCls, afterCls) := scanCssIdent cs (i + 1)
      | throw s!"invalid view-transition class in '{raw}'"
    let cls := cssUnescape rawCls
    if cls.isEmpty || isForbiddenCssWideIdent cls then
      throw s!"invalid view-transition class '{cls}'"
    if classes.size >= 32 then
      throw "view-transition class selector exceeds 32 classes"
    classes := classes.push cls
    i := afterCls
  if !hadStar && nameOpt.isNone && classes.isEmpty then
    throw s!"empty view-transition selector argument '{raw}'"
  return (nameOpt, classes)

/-- Parse comma-separated `<custom-ident>#` for `:active-view-transition-type(...)`. -/
private def parseActiveVtTypes (raw : String) : Except String (Array String) := do
  let parts := splitTop raw ','
  if parts.isEmpty then throw "empty :active-view-transition-type() argument"
  let mut types : Array String := #[]
  for part in parts do
    let trimmed := strTrim part
    let cs := trimmed.toList.toArray
    if cs.isEmpty then throw s!"empty type in :active-view-transition-type({raw})"
    let some (rawIdent, endIdx) := scanCssIdent cs 0
      | throw s!"invalid type '{trimmed}' in :active-view-transition-type()"
    if endIdx != cs.size then
      throw s!"invalid type '{trimmed}' in :active-view-transition-type()"
    let ident := cssUnescape rawIdent
    if ident.isEmpty || isForbiddenCssWideIdent ident || ident.toLower == "none" then
      throw s!"forbidden type '{ident}' in :active-view-transition-type()"
    if types.size >= 32 then
      throw ":active-view-transition-type() exceeds 32 types"
    types := types.push ident
  return types

/-- Parse comma-separated `<ident> | <string>` language ranges for `:lang(...)` (Selectors 4). -/
private def parseLangRanges (raw : String) : Except String (Array String) := do
  let parts := splitTop raw ','
  if parts.isEmpty then throw "empty :lang() argument"
  let mut ranges : Array String := #[]
  for part in parts do
    let trimmed := strTrim part
    let cs := trimmed.toList.toArray
    if cs.isEmpty then throw s!"empty range in :lang({raw})"
    let rangeStr ←
      if cs[0]! == '"' || cs[0]! == '\'' then
        let q := cs[0]!
        let mut e := 1
        while e < cs.size && cs[e]! != q do
          e := e + (if cs[e]! == '\\' then 2 else 1)
        if e + 1 != cs.size then throw s!"invalid string '{trimmed}' in :lang()"
        let s := cssUnescape (charsSlice cs 1 e)
        if s.isEmpty then throw s!"empty string in :lang({raw})"
        pure s
      else
        let some (rawIdent, endIdx) := scanCssIdent cs 0
          | throw s!"invalid language range '{trimmed}' in :lang()"
        if endIdx != cs.size then
          throw s!"invalid language range '{trimmed}' in :lang()"
        let ident := cssUnescape rawIdent
        if ident.isEmpty then throw s!"empty ident in :lang({raw})"
        pure ident
    if ranges.size >= 32 then
      throw ":lang() exceeds 32 language ranges"
    ranges := ranges.push rangeStr
  return ranges

/-- Parse a complex selector into `[(combinatorFromLeft, compound)]` left-to-right. -/
private def parseComplex (sel : String) : Except String (Array (Option String × ParsedCompound)) := Id.run do
  let s := strTrim sel
  let cs := s.toList.toArray
  let n := cs.size
  let mut out : Array (Option String × ParsedCompound) := #[]
  let mut k := 0
  let mut comb : Option String := none
  while k < n do
    let mut ws := false
    while k < n && isCssWs cs[k]! do
      k := k + 1
      ws := true
    if k >= n then break
    if cs[k]! == '>' || cs[k]! == '+' || cs[k]! == '~' then
      if !out.isEmpty && comb.isNone then
        comb := some (if cs[k]! == '>' then "child" else if cs[k]! == '+' then "next" else "later")
      else
        return .error s!"bad combinator in '{sel}'"
      k := k + 1
      while k < n && isCssWs cs[k]! do
        k := k + 1
      if k >= n then
        return .error s!"dangling combinator in '{sel}'"
    else if !out.isEmpty && ws then
      comb := some "descendant"
    let mut cp : ParsedCompound := {}
    let start := k
    while k < n && !isCssWs cs[k]! &&
          cs[k]! != '>' && cs[k]! != '+' && cs[k]! != '~' do
      let c := cs[k]!
      if c == '*' then
        if k != start then
          return .error s!"bad universal selector in '{sel}'"
        cp := { cp with tag := some "*" }
        k := k + 1
      else if c == '.' then
        let some (rawCls, nextK) := scanCssIdent cs (k + 1)
          | return .error s!"bad class in '{sel}'"
        cp := { cp with classes := cp.classes.push (cssUnescape rawCls) }
        k := nextK
      else if c == '#' then
        let some (rawId, nextK) := scanCssIdent cs (k + 1)
          | return .error s!"bad id in '{sel}'"
        cp := { cp with ids := cp.ids.push rawId }
        k := nextK
      else if c == '[' then
        let mut e := k + 1
        while e < n && cs[e]! != ']' do
          if cs[e]! == '"' || cs[e]! == '\'' then
            let q := cs[e]!
            e := e + 1
            while e < n && cs[e]! != q do
              e := e + (if cs[e]! == '\\' then 2 else 1)
            if e < n then e := e + 1
          else if cs[e]! == '\\' then e := scanEscapeEnd cs e
          else e := e + 1
        if e >= n then
          return .error s!"unclosed attribute selector in '{sel}'"
        match parseAttrBody (charsSlice cs (k + 1) e) with
        | .ok attr => cp := { cp with attrs := cp.attrs.push attr }
        | .error msg => return .error msg
        k := e + 1
      else if c == ':' then
        let pe := k + 1 < n && cs[k + 1]! == ':'
        let namePos := k + (if pe then 2 else 1)
        let some (rawPseudo, afterPseudo) := scanCssIdent cs namePos
          | return .error s!"bad pseudo in '{sel}'"
        let pName := rawPseudo.toLower
        k := afterPseudo
        let mut argOpt : Option String := none
        if k < n && cs[k]! == '(' then
          let argStart := k + 1
          let mut depth : Nat := 1
          let mut e := argStart
          while e < n && depth > 0 do
            if cs[e]! == '"' || cs[e]! == '\'' then
              let q := cs[e]!
              e := e + 1
              while e < n && cs[e]! != q do
                e := e + (if cs[e]! == '\\' then 2 else 1)
              if e < n then e := e + 1
            else if cs[e]! == '\\' then e := scanEscapeEnd cs e
            else
              if cs[e]! == '(' then depth := depth + 1
              else if cs[e]! == ')' then depth := depth - 1
              e := e + 1
          if depth != 0 then
            return .error s!"unclosed pseudo argument in '{sel}'"
          argOpt := some (charsSlice cs argStart (e - 1))
          k := e
        if pe || pName == "before" || pName == "after" || pName == "first-line" || pName == "first-letter" then
          if isVtFunctionalPseudo pName then
            match argOpt with
            | none => return .error s!"missing argument on pseudo-element ::{pName} in '{sel}'"
            | some rawArg =>
              match parseVtPseudoArg rawArg with
              | .ok _ => pure ()
              | .error msg => return .error msg
          else if argOpt.isSome then
            return .error s!"unexpected argument on pseudo-element ::{pName} in '{sel}'"
          cp := { cp with pelements := cp.pelements.push (pName, argOpt) }
        else
          if pName == "dir" then
            match argOpt with
            | none => return .error s!"missing :dir() argument in '{sel}'"
            | some rawDir =>
              match parseDirIdent rawDir with
              | .ok _ => pure ()
              | .error msg => return .error msg
          else if pName == "active-view-transition" then
            if argOpt.isSome then
              return .error s!"unexpected argument on :active-view-transition in '{sel}'"
          else if pName == "active-view-transition-type" then
            match argOpt with
            | none => return .error s!"missing :active-view-transition-type() argument in '{sel}'"
            | some rawTypes =>
              match parseActiveVtTypes rawTypes with
              | .ok _ => pure ()
              | .error msg => return .error msg
          else if pName == "lang" then
            match argOpt with
            | none => return .error s!"missing :lang() argument in '{sel}'"
            | some rawLang =>
              match parseLangRanges rawLang with
              | .ok _ => pure ()
              | .error msg => return .error msg
          cp := { cp with pseudos := cp.pseudos.push (pName, argOpt) }
      else
        if k != start then
          return .error s!"bad selector '{sel}'"
        let some (rawTag, nextK) := scanCssIdent cs k
          | return .error s!"bad selector '{sel}'"
        cp := { cp with tag := some rawTag.toLower }
        k := nextK
    if k == start then
      return .error s!"empty compound in '{sel}'"
    out := out.push (comb, cp)
    comb := none
  return .ok out

private def specLt (x y : Nat × Nat × Nat) : Bool :=
  if x.1 != y.1 then x.1 < y.1
  else if x.2.1 != y.2.1 then x.2.1 < y.2.1
  else x.2.2 < y.2.2

/-- W3C Selectors Level 4 specificity `(id, class+attr+pseudoClass, type+pseudoElement)`. -/
partial def specificity (sel : String) : Nat × Nat × Nat := Id.run do
  let .ok parts := parseComplex sel
    | return (0, 0, 0)
  let mut a := 0
  let mut b := 0
  let mut c := 0
  for (_, cp) in parts do
    a := a + cp.ids.size
    b := b + cp.classes.size + cp.attrs.size
    for (name, argOpt) in cp.pseudos do
      if name == "where" then
        pure ()
      else if (name == "is" || name == "not" || name == "has" || name == "matches") && argOpt.isSome then
        let arg := argOpt.getD ""
        let mut best : Nat × Nat × Nat := (0, 0, 0)
        for sub in splitTop arg ',' do
          if name == "is" then
            if let .ok argumentParts := parseComplex sub then
              if argumentParts.any (fun (_, c) => !c.pelements.isEmpty) then continue
          let relative := strTrim sub
          let argument := if name == "has" && (relative.startsWith ">" || relative.startsWith "+" || relative.startsWith "~") then strTrim (strDrop relative 1) else relative
          let sp := specificity argument
          if specLt best sp then
            best := sp
        a := a + best.1
        b := b + best.2.1
        c := c + best.2.2
      else
        b := b + 1
    if let some t := cp.tag then
      if t != "*" then
        c := c + 1
    for (peName, peArg) in cp.pelements do
      if isVtFunctionalPseudo peName then
        if let some rawArg := peArg then
          if let .ok (vtName, vtClasses) := parseVtPseudoArg rawArg then
            c := c + (if vtName.isSome then 1 else 0) + vtClasses.size
      else
        c := c + 1
  return (a, b, c)

/-- Pack `(a, b, c)` specificity into `UInt32` (`min a 255 <<< 16 ||| min b 255 <<< 8 ||| min c 255`). -/
def packSpecificity (a b c : Nat) : UInt32 :=
  let a' := UInt32.ofNat (Nat.min a 255)
  let b' := UInt32.ofNat (Nat.min b 255)
  let c' := UInt32.ofNat (Nat.min c 255)
  (a' <<< 16) ||| (b' <<< 8) ||| c'

private def selectorInt32 (raw : String) : Except String Int := do
  let negative := raw.startsWith "-"
  let digits := if negative || raw.startsWith "+" then strDrop raw 1 else raw
  if digits.isEmpty || !digits.toList.all isAsciiDigit then throw "invalid An+B integer"
  let some n := digits.toNat? | throw "invalid An+B integer"
  let value := if negative then -(Int.ofNat n) else Int.ofNat n
  if value < -2147483648 || value > 2147483647 then throw "An+B coefficient exceeds i32"
  return value

/-- Parse integer An+B, preserving token boundaries around the n coefficient. -/
private def parseNth (raw : String) : Except String (Int × Int) := do
  let value := (strTrim raw).toLower
  if value == "odd" then return (2, 1)
  if value == "even" then return (2, 0)
  match value.splitOn "n" with
  | [integer] => return (0, ← selectorInt32 integer)
  | [left, right] =>
    if left != strTrim left then throw "whitespace between An+B coefficient and n"
    let a ← if left == "" || left == "+" then pure 1 else if left == "-" then pure (-1) else selectorInt32 left
    let tail := strTrim right
    let b ← if tail.isEmpty then pure 0 else do
      if !tail.startsWith "+" && !tail.startsWith "-" then throw "An+B offset requires a sign"
      selectorInt32 ((strTake tail 1) ++ strTrim (strDrop tail 1))
    return (a, b)
  | _ => throw "invalid An+B expression"

private partial def structuralPseudo (depth : Nat) (name : String) (arg : Option String) : Except String (Array StructuralTest) := do
  if depth > 16 then throw "structural selector nesting exceeds 16"
  if name == "not" then
    let some inner := arg | throw "missing :not argument"
    let mut result := #[]
    for branch in splitTop inner ',' do
      let parts ← parseComplex branch
      if parts.size != 1 then throw "complex argument to :not"
      let cp := parts[0]!.2
      if cp.tag.isSome || !cp.classes.isEmpty || !cp.ids.isEmpty || !cp.attrs.isEmpty ||
          !cp.pelements.isEmpty || cp.pseudos.size != 1 then
        throw "non-atomic structural argument to :not"
      let (n, a) := cp.pseudos[0]!
      let tests ← structuralPseudo (depth + 1) n a
      if tests.size != 1 then throw "negation of structural conjunction needs selector alternatives"
      let t := tests[0]!
      result := result.push { t with negated := !t.negated }
    if result.isEmpty then throw "empty :not argument"
    return result
  let alias : Option (Nat × Int × Int) := if name == "first-child" then some (1, 0, 1) else
    if name == "last-child" then some (2, 0, 1) else
    if name == "only-child" then some (3, 0, 0) else
    if name == "first-of-type" then some (4, 0, 1) else
    if name == "last-of-type" then some (5, 0, 1) else
    if name == "only-of-type" then some (6, 0, 0) else none
  if let some (k, a, b) := alias then
    if arg.isSome then throw s!"unexpected :{name} argument"
    return #[{ kind := UInt8.ofNat k, a, b }]
  let k := if name == "nth-child" then 1 else if name == "nth-last-child" then 2 else
    if name == "nth-of-type" then 4 else if name == "nth-last-of-type" then 5 else 0
  if k == 0 then throw s!"pseudo-class :{name}"
  let some raw := arg | throw s!"missing :{name} argument"
  let (a, b) ← parseNth raw
  return #[{ kind := UInt8.ofNat k, a, b }]

private def asciiLowerString (s : String) : String :=
  String.ofList (s.toList.map fun c => if c >= 'A' && c <= 'Z' then Char.ofNat (c.toNat + 32) else c)

/-- A syntax error is safely discardable in forgiving lists only when no
    unimplemented namespace/column syntax could explain it. -/
private def forgivingInvalid (sel : String) : Bool := Id.run do
  let cs := sel.toList.toArray
  let mut i := 0
  while i < cs.size do
    if cs[i]! == '\\' then i := scanEscapeEnd cs i
    else if cs[i]! == '"' || cs[i]! == '\'' then
      let q := cs[i]!
      i := i + 1
      while i < cs.size && cs[i]! != q do
        i := if cs[i]! == '\\' then scanEscapeEnd cs i else i + 1
      i := i + 1
    else
      if cs[i]! == '|' && !(i + 1 < cs.size && cs[i + 1]! == '=') then return false
      i := i + 1
  return true

/-- Logical arguments remain independent chains anchored at the originating
    element. They are never merged into the outer ancestor path. -/
private partial def nativePartsResult (parts : Array (Option String × ParsedCompound))
    (depth : Nat := 0) (insideHas : Bool := false) : Except String (Array ChainCompound) := do
  if depth > 16 then throw "selector predicate depth exceeds 16"
  if parts.isEmpty || parts.size > 255 then throw "selector chain length outside 1..255"
  let mut chain : Array ChainCompound := Array.mkEmpty parts.size
  let len := parts.size
  let mut nodes := parts.size
  for step in [0:len] do
    let idx := len - 1 - step
    let (_, cp) := parts[idx]!
    let rightComb : Option String := if idx + 1 < len then parts[idx + 1]!.1 else none
    let code : UInt8 ←
      if idx == len - 1 then pure 0
      else if rightComb == some "descendant" then pure 1
      else if rightComb == some "child" then pure 2
      else if rightComb == some "next" then pure 3
      else if rightComb == some "later" then pure 4
      else throw s!"combinator {rightComb.getD "none"}"
    let mut peFlag : UInt8 := 0
    let mut extPeFlag : UInt8 := 0
    let mut vtNameOpt : Option String := none
    let mut vtClassesArr : Array String := #[]
    if !cp.pelements.isEmpty then
      let (pe0, peArg0) := cp.pelements[0]!
      if depth > 0 || idx != len - 1 || cp.pelements.size != 1 then
        throw s!"pseudo-element ::{pe0} in selector argument or ancestor"
      match pseudoElements.find? (fun (nm, _, _) => nm == pe0) with
      | some (_, fl, ext) =>
        peFlag := fl
        extPeFlag := ext
        if isVtFunctionalPseudo pe0 then
          let some rawArg := peArg0 | throw s!"missing argument on ::{pe0}"
          let (vn, vcs) ← parseVtPseudoArg rawArg
          vtNameOpt := vn
          vtClassesArr := vcs
      | none => throw s!"pseudo-element ::{pe0}"
    let mut tagCode : UInt8 := tagAny
    match cp.tag with
    | none | some "*" => tagCode := tagAny
    | some "html" => tagCode := tagHtml
    | some "body" => tagCode := tagBody
    | some t =>
      match tags.findIdx? (· == t) with
      | some ti => tagCode := UInt8.ofNat ti
      | none => throw s!"element <{t}>"
    let mut flags : UInt8 := peFlag
    let mut tests : Array StructuralTest := #[]
    let mut predicates : Array NativeSelectorPredicate := #[]
    for (pName, pArg) in cp.pseudos do
      if #["is", "where", "not", "has"].contains pName then
        if depth >= 16 then throw "selector predicate depth exceeds 16"
        if predicates.size >= 32 then throw "selector predicate count exceeds 32"
        if insideHas && pName == "has" then throw "nested :has is forbidden"
        let some arg := pArg | throw s!"missing :{pName} argument"
        let kind : UInt8 := if pName == "is" then 1 else if pName == "where" then 2 else if pName == "not" then 3 else 4
        let forgiving := kind == 1 || kind == 2
        let mut branches : Array NativeSelectorBranch := #[]
        let alternatives := splitTop arg ','
        for raw in alternatives do
          let mut sub := strTrim raw
          let mut leading : UInt8 := if kind == 4 then 1 else 0
          if kind == 4 then
            if sub.startsWith ">" then leading := 2
            else if sub.startsWith "+" then leading := 3
            else if sub.startsWith "~" then leading := 4
            if leading > 1 then sub := strTrim (strDrop sub 1)
          let parsed := parseComplex sub
          match parsed with
          | .error why =>
            if forgiving && forgivingInvalid sub then continue
            throw s!"argument to :{pName}: {why}"
          | .ok argument =>
            if argument.isEmpty then
              if forgiving then continue
              throw s!"empty :{pName} argument"
            -- Pseudo-elements are certainly invalid in these forgiving arms.
            if forgiving && argument.any (fun (_, c) => !c.pelements.isEmpty) then continue
            if branches.size >= 64 then throw "selector predicate exceeds 64 branches"
            let branch ← nativePartsResult argument (depth + 1) (insideHas || kind == 4)
            nodes ← NativeSelector.validateChain branch (depth + 1) (insideHas || kind == 4) nodes
            branches := branches.push { leadingCombinator := leading, chain := branch }
        if branches.isEmpty && !forgiving then throw s!"empty :{pName} branch list"
        predicates := predicates.push { kind, branches }
      else if #["first-child", "last-child", "only-child", "nth-child", "nth-last-child", "first-of-type", "last-of-type", "only-of-type", "nth-of-type", "nth-last-of-type"].contains pName then
        tests := tests ++ (← structuralPseudo 0 pName pArg)
      else if pName == "dir" then
        if depth >= 16 then throw "selector predicate depth exceeds 16"
        if predicates.size >= 32 then throw "selector predicate count exceeds 32"
        let some rawDir := pArg | throw "missing :dir() argument"
        let dirKind ← parseDirIdent rawDir
        predicates := predicates.push { kind := dirKind, branches := #[] }
      else if pName == "scope" && pArg.isNone then
        if depth >= 16 then throw "selector predicate depth exceeds 16"
        if predicates.size >= 32 then throw "selector predicate count exceeds 32"
        predicates := predicates.push { kind := 8, branches := #[] }
      else if pName == "active-view-transition" && pArg.isNone then
        if depth >= 16 then throw "selector predicate depth exceeds 16"
        if predicates.size >= 32 then throw "selector predicate count exceeds 32"
        predicates := predicates.push { kind := 9, branches := #[] }
      else if pName == "active-view-transition-type" then
        if depth >= 16 then throw "selector predicate depth exceeds 16"
        if predicates.size >= 32 then throw "selector predicate count exceeds 32"
        let some rawTypes := pArg | throw "missing :active-view-transition-type() argument"
        let vtTypes ← parseActiveVtTypes rawTypes
        predicates := predicates.push { kind := 10, branches := #[], vtTypes }
      else if pName == "lang" then
        if depth >= 16 then throw "selector predicate depth exceeds 16"
        if predicates.size >= 32 then throw "selector predicate count exceeds 32"
        let some rawLang := pArg | throw "missing :lang() argument"
        let ranges ← parseLangRanges rawLang
        predicates := predicates.push { kind := 11, branches := #[], vtTypes := ranges }
      else if pName == "root" && pArg.isNone then
        if tagCode == tagAny then tagCode := tagRoot
        else if tagCode != tagRoot then
          if predicates.size >= 32 then throw "selector predicate count exceeds 32"
          let root : ChainCompound := { combinator := 0, tag := tagRoot, pseudo := 0, classes := #[], attrs := #[] }
          predicates := predicates.push { kind := 1, branches := #[{ leadingCombinator := 0, chain := #[root] }] }
      else if pArg.isNone then
        match pseudos.find? (fun (nm, _) => nm == pName) with
        | some (_, fl) => flags := flags ||| fl
        | none => throw s!"pseudo-class :{pName} (valid syntax, native state unsupported)"
      else throw s!"pseudo-class :{pName} (valid syntax, native predicate unsupported)"
    let mut attrs : Array AttrMatcher := #[]
    for rawId in cp.ids do
      attrs := attrs.push { name := "id", op := 1, val := some (cssUnescape rawId), namespaceId := 1 }
    for a in cp.attrs do
      let fullName := asciiLowerString (cssUnescape a.name)
      let data := fullName.startsWith "data-"
      let name := if data then strDrop fullName 5 else fullName
      if name.isEmpty then throw "empty attribute name"
      let op : UInt8 := if a.op == "exists" then 0 else if a.op == "=" then 1 else
        if a.op == "~=" then 2 else if a.op == "|=" then 3 else if a.op == "^=" then 4 else
        if a.op == "$=" then 5 else if a.op == "*=" then 6 else 255
      if op == 255 then throw s!"attribute operator {a.op}"
      let attrFlags : UInt8 := if a.flag == some "i" then 1 else if a.flag == some "s" then 2 else 0
      attrs := attrs.push { name, op, val := a.val.map cssUnescape, flags := attrFlags, namespaceId := if data then 0 else 1 }
    chain := chain.push { combinator := code, tag := tagCode, pseudo := flags, classes := cp.classes, attrs, tests, predicates, extPseudo := extPeFlag, vtName := vtNameOpt, vtClasses := vtClassesArr }
  return chain

def nativeChainsResult (sel : String) : Except String (Array (Array ChainCompound)) := do
  let chain ← nativePartsResult (← parseComplex sel)
  let _ ← NativeSelector.validateChain chain
  return #[chain]

def nativeChainResult (sel : String) : Except String (Array ChainCompound) := do
  let chain ← nativePartsResult (← parseComplex sel)
  let _ ← NativeSelector.validateChain chain
  return chain

/-- Right-to-left native selector chain, or `none` if unsupported natively. -/
def nativeChain (sel : String) : Option (Array ChainCompound) :=
  (nativeChainResult sel).toOption

/-! ## `@media` Parsing (Media Queries Level 3 & Level 4 Range Syntax) -/

private def parsePxValue (raw : String) : Option Float := Id.run do
  let s := (strTrim raw).toLower
  if s.isEmpty then return none
  let (numPart, factor) :=
    if s.endsWith "rem" then (strTake s (s.length - 3), 16.0)
    else if s.endsWith "em" then (strTake s (s.length - 2), 16.0)
    else if s.endsWith "px" then (strTake s (s.length - 2), 1.0)
    else (s, 1.0)
  if numPart != strTrim numPart then return none
  let some v := parseCssFloat? numPart
    | return none
  if numPart == s && v != 0 then return none
  let px := v * factor
  if !px.isFinite then return none
  return some px

private def tighterBound (lower : Bool) (a : Option Float) (sa : Bool) (b : Option Float) (sb : Bool) : Option Float × Bool :=
  match a, b with
  | some x, some y =>
    let xf := Ffi.f32Round x
    let yf := Ffi.f32Round y
    if xf == yf then (some x, sa || sb)
    else if (if lower then xf > yf else xf < yf) then (some x, sa) else (some y, sb)
  | some x, none => (some x, sa)
  | none, some y => (some y, sb)
  | none, none => (none, false)

def mediaAnd (a b : MediaCond) : MediaCond :=
  let (mn, mns) := tighterBound true a.min a.minStrict b.min b.minStrict
  let (mx, mxs) := tighterBound false a.max a.maxStrict b.max b.maxStrict
  let (hn, hns) := tighterBound true a.minHeight a.minHeightStrict b.minHeight b.minHeightStrict
  let (hx, hxs) := tighterBound false a.maxHeight a.maxHeightStrict b.maxHeight b.maxHeightStrict
  let (an, ans) := tighterBound true a.minAspect a.minAspectStrict b.minAspect b.minAspectStrict
  let (ax, axs) := tighterBound false a.maxAspect a.maxAspectStrict b.maxAspect b.maxAspectStrict
  { min := mn, max := mx, minStrict := mns, maxStrict := mxs,
    minHeight := hn, maxHeight := hx, minHeightStrict := hns, maxHeightStrict := hxs,
    minAspect := an, maxAspect := ax, minAspectStrict := ans, maxAspectStrict := axs,
    portrait := a.portrait || b.portrait, landscape := a.landscape || b.landscape,
    dark := a.dark || b.dark, light := a.light || b.light, hover := a.hover || b.hover,
    requirements := a.requirements ||| b.requirements }

private def parseMediaNumber (axis value : String) : Option Float := do
  if axis != "aspect-ratio" then parsePxValue value else do
    let parts := value.splitOn "/"
    let (n, d) ← match parts with
      | [n] => some (n, "1")
      | [n,d] => some (n,d)
      | _ => none
    let num ← parseCssFloat? (strTrim n)
    let den ← parseCssFloat? (strTrim d)
    if !num.isFinite || !den.isFinite || num < 0 || den <= 0 then none else do
      let ratio := num / den
      if ratio.isFinite then some ratio else none

private def applyMediaRight (cond : MediaCond) (axis op : String) (v : Float) : Option MediaCond := do
  let lower := op == ">" || op == ">="
  let upper := op == "<" || op == "<="
  if !lower && !upper && op != "=" then none else do
    let mn := if lower || op == "=" then some v else none
    let mx := if upper || op == "=" then some v else none
    let strictMin := op == ">"
    let strictMax := op == "<"
    let bound : MediaCond ← if axis == "width" then some {min:=mn,max:=mx,minStrict:=strictMin,maxStrict:=strictMax}
      else if axis == "height" then some {minHeight:=mn,maxHeight:=mx,minHeightStrict:=strictMin,maxHeightStrict:=strictMax}
      else if axis == "aspect-ratio" then some {minAspect:=mn,maxAspect:=mx,minAspectStrict:=strictMin,maxAspectStrict:=strictMax}
      else none
    some (mediaAnd cond bound)

private def applyMediaLeft (cond : MediaCond) (axis : String) (v : Float) (op : String) : Option MediaCond :=
  applyMediaRight cond axis (if op == "<" then ">" else if op == "<=" then ">=" else if op == ">" then "<" else if op == ">=" then "<=" else op) v

/-- Tokenize a media range expression into `(ident/value)` and comparison ops `<=`, `>=`, `<`, `>`. -/
private def tokenizeRange (s : String) : Array String := Id.run do
  let cs := s.toList.toArray
  let n := cs.size
  let mut toks : Array String := #[]
  let mut cur : Array Char := #[]
  let mut i := 0
  while i < n do
    let c := cs[i]!
    if c == '<' || c == '>' || c == '=' then
      let tok := strTrim (String.ofList cur.toList)
      if !tok.isEmpty then toks := toks.push tok
      cur := #[]
      if (c == '<' || c == '>') && i + 1 < n && cs[i + 1]! == '=' then
        toks := toks.push (charsSlice cs i (i + 2))
        i := i + 2
      else
        toks := toks.push (String.ofList [c])
        i := i + 1
    else
      cur := cur.push c
      i := i + 1
  let last := strTrim (String.ofList cur.toList)
  if !last.isEmpty then toks := toks.push last
  return toks

private def parseMediaFeature (inner : String) (cond : MediaCond) : Option MediaCond := Id.run do
  -- `feat: val` form
  if let [featRaw, valRaw] := inner.splitOn ":" then
    let feat := strTrim featRaw
    let val := strTrim valRaw
    let axis := if feat.startsWith "min-" || feat.startsWith "max-" then strDrop feat 4 else feat
    if axis == "width" || axis == "height" || axis == "aspect-ratio" then
      let some v := parseMediaNumber axis val | return none
      return applyMediaRight cond axis (if feat.startsWith "min-" then ">=" else if feat.startsWith "max-" then "<=" else "=") v
    else if feat == "orientation" then
      if val == "portrait" then return some (mediaAnd cond {portrait:=true})
      else if val == "landscape" then return some (mediaAnd cond {landscape:=true})
      else return none
    else if feat == "hover" && val == "hover" then
      return some { cond with hover := true }
    else if feat == "hover" && val == "none" then
      return some { cond with requirements := cond.requirements ||| MediaRequirements.noHover }
    else if feat == "prefers-reduced-motion" then
      if val == "reduce" then
        return some { cond with requirements := cond.requirements ||| MediaRequirements.reduceMotion }
      else if val == "no-preference" then
        return some { cond with requirements := cond.requirements ||| MediaRequirements.normalMotion }
      else return none
    else if feat == "pointer" || feat == "any-pointer" then
      let mask := if feat == "pointer" then
          if val == "none" then MediaRequirements.pointerNone else if val == "coarse" then MediaRequirements.pointerCoarse else if val == "fine" then MediaRequirements.pointerFine else 0
        else
          if val == "none" then MediaRequirements.anyPointerNone else if val == "coarse" then MediaRequirements.anyPointerCoarse else if val == "fine" then MediaRequirements.anyPointerFine else 0
      if mask == 0 then return none
      return some { cond with requirements := cond.requirements ||| mask }
    else if feat == "any-hover" then
      if val == "hover" then
        return some { cond with requirements := cond.requirements ||| MediaRequirements.anyHover }
      else if val == "none" then
        return some { cond with requirements := cond.requirements ||| MediaRequirements.noAnyHover }
      else return none
    else if feat == "prefers-color-scheme" then
      if val == "dark" then return some { cond with dark := true }
      else if val == "light" then return some { cond with light := true }
      else return none
    else
      return none
  let toks := tokenizeRange inner
  let isAxis := fun a => a == "width" || a == "height" || a == "aspect-ratio"
  if toks.size == 3 then
    if isAxis toks[0]! then
      let some v := parseMediaNumber toks[0]! toks[2]! | return none
      return applyMediaRight cond toks[0]! toks[1]! v
    else if isAxis toks[2]! then
      let some v := parseMediaNumber toks[2]! toks[0]! | return none
      return applyMediaLeft cond toks[2]! v toks[1]!
    else return none
  else if toks.size == 5 && isAxis toks[2]! then
    let left := toks[1]!
    let right := toks[3]!
    if !(((left == "<" || left == "<=") && (right == "<" || right == "<=")) ||
         ((left == ">" || left == ">=") && (right == ">" || right == ">="))) then return none
    let some v1 := parseMediaNumber toks[2]! toks[0]! | return none
    let some v2 := parseMediaNumber toks[2]! toks[4]! | return none
    let some c := applyMediaLeft cond toks[2]! v1 left | return none
    return applyMediaRight c toks[2]! right v2
  else return none

/-- Split top-level AND tokens; whitespace before `(` is required, while a preceding `)` already ends its token. -/
private def splitMediaAnd (q : String) : Array String := Id.run do
  let cs := q.toList.toArray
  let n := cs.size
  let mut out : Array String := #[]
  let mut start := 0
  let mut depth : Int := 0
  let mut i := 0
  while i < n do
    let c := cs[i]!
    if c == '(' then
      depth := depth + 1
      i := i + 1
    else if c == ')' then
      depth := depth - 1
      i := i + 1
    else if depth == 0 && i > 0 && (isCssWs cs[i - 1]! || cs[i - 1]! == ')') &&
            i + 4 <= n && cs[i]! == 'a' && cs[i + 1]! == 'n' && cs[i + 2]! == 'd' &&
            isCssWs cs[i + 3]! then
      let stop := if isCssWs cs[i - 1]! then i - 1 else i
      out := out.push (strTrim (charsSlice cs start stop))
      start := i + 3
      i := i + 3
    else
      i := i + 1
  out := out.push (strTrim (charsSlice cs start n))
  return out

/-- Split on top-level ` or ` (used only to reject OR in container conditions). -/
private def splitMediaOr (q : String) : Array String := Id.run do
  let cs := q.toList.toArray
  let mut out : Array String := #[]
  let mut start := 0
  let mut depth : Int := 0
  let mut i := 0
  while i < cs.size do
    let c := cs[i]!
    if c == '(' then depth := depth + 1
    else if c == ')' then depth := depth - 1
    else if depth == 0 && i > 0 && (isCssWs cs[i-1]! || cs[i-1]! == ')') && i + 3 <= cs.size &&
        cs[i]!.toLower == 'o' && cs[i+1]!.toLower == 'r' && (i + 2 == cs.size || isCssWs cs[i+2]! || cs[i+2]! == '(') then
      out := out.push (charsSlice cs start i); start := i + 2
    i := i + 1
  out := out.push (charsSlice cs start cs.size)
  return out

/-- Negation of one discrete media feature. Compound negation remains an explicit
    unsupported query until it can be represented as alternatives. -/
private def negateMediaAtom (atom : String) : Option MediaCond := do
  if atom == "screen" then return { requirements := MediaRequirements.print }
  if atom == "print" then return { requirements := MediaRequirements.screen }
  if !atom.startsWith "(" || !atom.endsWith ")" then none else do
    let c ← parseMediaFeature (strTrim (strTake (strDrop atom 1) (atom.length - 2))) {}
    if c.portrait then return {landscape:=true}
    if c.landscape then return {portrait:=true}
    if c.min.isSome && c.max.isNone then return {max:=c.min,maxStrict:=!c.minStrict}
    if c.max.isSome && c.min.isNone then return {min:=c.max,minStrict:=!c.maxStrict}
    if c.minHeight.isSome && c.maxHeight.isNone then return {maxHeight:=c.minHeight,maxHeightStrict:=!c.minHeightStrict}
    if c.maxHeight.isSome && c.minHeight.isNone then return {minHeight:=c.maxHeight,minHeightStrict:=!c.maxHeightStrict}
    if c.minAspect.isSome && c.maxAspect.isNone then return {maxAspect:=c.minAspect,maxAspectStrict:=!c.minAspectStrict}
    if c.maxAspect.isSome && c.minAspect.isNone then return {minAspect:=c.maxAspect,minAspectStrict:=!c.maxAspectStrict}
    if c.hover then return { requirements := MediaRequirements.noHover }
    if c.dark then return { light := true }
    if c.light then return { dark := true }
    let r := c.requirements
    if r == MediaRequirements.noHover then return { hover := true }
    if r == MediaRequirements.reduceMotion then return { requirements := MediaRequirements.normalMotion }
    if r == MediaRequirements.normalMotion then return { requirements := MediaRequirements.reduceMotion }
    if r == MediaRequirements.anyHover then return { requirements := MediaRequirements.noAnyHover }
    if r == MediaRequirements.noAnyHover then return { requirements := MediaRequirements.anyHover }
    none

/-- Query-level NOT applies to the whole query. `all and <atom>` has the
    same complement as <atom>; multiple effective conjuncts would require OR
    and are deliberately not represented by a conjunctive MediaCond. -/
private def negateMediaQuery (query : String) : Option MediaCond := do
  match (splitMediaAnd query).toList with
  | [atom] => negateMediaAtom atom
  | ["all", atom] =>
    if atom.startsWith "(" && atom.endsWith ")" then negateMediaAtom atom else none
  | _ => none

/-- Parse a single `@media` query conjunct list and combine with `cur`. -/
def parseMedia (q : String) (cur : MediaCond := {}) : Option MediaCond := Id.run do
  let q0 := (cleanDeclValue q false).toLower
  if q0.isEmpty then return none
  if q0.startsWith "not " then
    return (negateMediaQuery (strTrim (strDrop q0 3))).map (mediaAnd cur)
  if q0 == "not" then return none
  let q1 :=
    if q0.startsWith "only " || q0.startsWith "only\t" then
      strTrim (strDrop q0 4)
    else q0
  let mut cond := cur
  for rawPart in splitMediaAnd q1 do
    let part := strTrim rawPart
    if part == "all" then continue
    if part == "screen" then
      cond := { cond with requirements := cond.requirements ||| MediaRequirements.screen }
      continue
    if part == "print" then
      cond := { cond with requirements := cond.requirements ||| MediaRequirements.print }
      continue
    if part == "speech" then return none
    if part.startsWith "(" && part.endsWith ")" && part.length >= 2 then
      let inner := strTrim (strTake (strDrop part 1) (part.length - 2))
      match parseMediaFeature inner cond with
      | some next => cond := next
      | none => return none
    else
      return none
  return some cond

/-- Parse comma-separated `@media` prelude into alternatives (`none` for unsupported branches). -/
def parseMediaAlts (prelude : String) (cur : MediaCond := {}) : Array (Option MediaCond) := Id.run do
  let mut alts : Array (Option MediaCond) := #[]
  for rawQ in splitTop prelude ',' do
    let q := strTrim rawQ
    if q.isEmpty then continue
    alts := alts.push (parseMedia q cur)
  return alts

/-! ## `@container` Parsing (CSS Conditional 5 size queries) -/

/-- Length with retained unit: 0 px, 1 rem, 2 em, 3 ch, 4 rch. Other units stay unsupported. -/
private def parseContainerLength (raw : String) : Option (Float × UInt8) := Id.run do
  let s := (strTrim raw).toLower
  if s.isEmpty then return none
  let (numPart, unit) :=
    if s.endsWith "rem" then (strTake s (s.length - 3), (1 : UInt8))
    else if s.endsWith "rch" then (strTake s (s.length - 3), 4)
    else if s.endsWith "em" then (strTake s (s.length - 2), 2)
    else if s.endsWith "ch" then (strTake s (s.length - 2), 3)
    else if s.endsWith "px" then (strTake s (s.length - 2), 0)
    else (s, 0)
  if numPart.isEmpty || numPart != strTrim numPart then return none
  let some v := parseCssFloat? numPart | return none
  if numPart == s && v != 0 then return none
  if !v.isFinite then return none
  return some (v, unit)

private def containerAxis (feature : String) : Option UInt8 :=
  if feature == "width" || feature == "inline-size" then some 0
  else if feature == "height" || feature == "block-size" then some 1
  else if feature == "aspect-ratio" then some 2
  else none

private def containerAtomFor (axis : UInt8) (op : String) (raw : String) : Option (Array ContainerAtom) := do
  let (v, unit) ← if axis == 2 then (parseMediaNumber "aspect-ratio" raw).map (·, (0 : UInt8)) else parseContainerLength raw
  let mk := fun (o : UInt8) => ({ axis, op := o, unit, value := v } : ContainerAtom)
  if op == ">=" then some #[mk 0] else if op == ">" then some #[mk 1]
  else if op == "<=" then some #[mk 2] else if op == "<" then some #[mk 3]
  else if op == "=" then some #[mk 0, mk 2] else none

private def flipRangeOp (op : String) : String :=
  if op == "<" then ">" else if op == "<=" then ">=" else if op == ">" then "<" else if op == ">=" then "<=" else op

private def parseContainerFeature (inner0 : String) : Except String (Array ContainerAtom) := do
  let inner := strTrim inner0
  let lower := inner.toLower
  if lower.startsWith "style(" || lower.startsWith "scroll-state(" || lower.startsWith "(" then
    throw "container style/scroll-state or nested condition"
  if let [featRaw, valRaw] := inner.splitOn ":" then
    let feat := (strTrim featRaw).toLower
    let val := (strTrim valRaw).toLower
    if feat == "orientation" then
      if val == "portrait" then return #[{ axis := 3, op := 0 }]
      if val == "landscape" then return #[{ axis := 3, op := 1 }]
      throw s!"orientation value {val}"
    let (rangeOp, base) :=
      if feat.startsWith "min-" then (">=", strDrop feat 4)
      else if feat.startsWith "max-" then ("<=", strDrop feat 4)
      else ("=", feat)
    let some axis := containerAxis base | throw s!"container feature {feat}"
    let some atoms := containerAtomFor axis rangeOp val | throw s!"container value {val}"
    return atoms
  let toks := (tokenizeRange inner).map (·.toLower)
  if toks.size == 3 then
    if let some axis := containerAxis toks[0]! then
      let some atoms := containerAtomFor axis toks[1]! toks[2]! | throw "container range value"
      return atoms
    if let some axis := containerAxis toks[2]! then
      let some atoms := containerAtomFor axis (flipRangeOp toks[1]!) toks[0]! | throw "container range value"
      return atoms
    throw "container range feature"
  if toks.size == 5 then
    let some axis := containerAxis toks[2]! | throw "container range feature"
    let l := toks[1]!; let r := toks[3]!
    if !(((l == "<" || l == "<=") && (r == "<" || r == "<=")) || ((l == ">" || l == ">=") && (r == ">" || r == ">="))) then
      throw "container range direction"
    let some a := containerAtomFor axis (flipRangeOp l) toks[0]! | throw "container range value"
    let some b := containerAtomFor axis r toks[4]! | throw "container range value"
    return a ++ b
  throw "container feature syntax"

private def negateContainerAtom (a : ContainerAtom) : ContainerAtom :=
  if a.axis == 3 then { a with op := if a.op == 0 then 1 else 0 }
  else { a with op := if a.op == 0 then 3 else if a.op == 1 then 2 else if a.op == 2 then 1 else 0 }

private def containerNameReserved (n : String) : Bool :=
  let l := n.toLower
  l == "none" || l == "and" || l == "or" || l == "not" || l == "default" ||
  l == "initial" || l == "inherit" || l == "unset" || l == "revert" || l == "revert-layer"

/-- Split `q` on top-level CSS logical keyword (`and` or `or`), case-insensitively,
    respecting balanced parentheses, quotes, and token boundaries (`ws`/`(`/`')'`). -/
private def splitContainerKeyword (q kw : String) : Array String := Id.run do
  let cs := q.toList.toArray
  let kcs := kw.toLower.toList.toArray
  let n := cs.size
  let kn := kcs.size
  let mut out : Array String := #[]
  let mut start := 0
  let mut depth : Int := 0
  let mut quote : Option Char := none
  let mut i := 0
  while i < n do
    let c := cs[i]!
    if let some qc := quote then
      if c == '\\' && i + 1 < n then i := i + 2
      else
        if c == qc then quote := none
        i := i + 1
    else if c == '"' || c == '\'' then
      quote := some c; i := i + 1
    else if c == '(' then depth := depth + 1; i := i + 1
    else if c == ')' then depth := depth - 1; i := i + 1
    else if depth == 0 && i > 0 && (isCssWs cs[i - 1]! || cs[i - 1]! == ')') && i + kn <= n then
      let mut eq := true
      for j in [0:kn] do
        if cs[i + j]!.toLower != kcs[j]! then eq := false
      let afterOk := i + kn < n && (isCssWs cs[i + kn]! || cs[i + kn]! == '(')
      if eq && afterOk then
        out := out.push (strTrim (charsSlice cs start i))
        start := i + kn
        i := i + kn
      else
        i := i + 1
    else
      i := i + 1
  out := out.push (strTrim (charsSlice cs start n))
  return out

/-- True iff `raw` is enclosed in a single balanced outer `(...)` pair (quote-aware). -/
private def isSingleParenGroup (raw : String) : Bool := Id.run do
  let cs := raw.toList.toArray
  if cs.size < 2 || cs[0]! != '(' || cs[cs.size - 1]! != ')' then return false
  let mut depth : Int := 0
  let mut quote : Option Char := none
  let mut i := 0
  while i < cs.size do
    let c := cs[i]!
    if let some qc := quote then
      if c == '\\' && i + 1 < cs.size then i := i + 2
      else
        if c == qc then quote := none
        i := i + 1
    else if c == '"' || c == '\'' then
      quote := some c; i := i + 1
    else
      if c == '(' then depth := depth + 1
      else if c == ')' then
        depth := depth - 1
        if depth < 0 then return false
        if depth == 0 && i + 1 < cs.size then return false
      i := i + 1
  return depth == 0 && quote.isNone

/-- If `raw` is a single `style(...)` functional notation call, return its trimmed inner string. -/
private def isStyleFuncCall (raw : String) : Option String := Id.run do
  let t := strTrim raw
  if t.length < 7 then return none
  if (strTake t 6).toLower != "style(" then return none
  let rest := strDrop t 5 -- starts with '('
  if !isSingleParenGroup rest then return none
  return some (strTrim (strTake (strDrop rest 1) (rest.length - 2)))

private def startsWithNotKeyword (s : String) : Bool :=
  let l := s.toLower
  if l.length < 4 || strTake l 3 != "not" then false
  else
    let c := (l.toList.toArray)[3]!
    isCssWs c || c == '('

/-- Parse a single `<style-feature>` (`--prop` or `--prop: value`). Non-custom properties
    fail explicitly rather than dropping silently. -/
private def parseStyleFeature (raw : String) : Except String ContainerQueryOp := do
  let t := strTrim raw
  if t.isEmpty then throw "empty container style() feature"
  let cs := t.toList.toArray
  let mut colonIdx : Option Nat := none
  let mut depth : Int := 0
  let mut quote : Option Char := none
  let mut i := 0
  while i < cs.size do
    let c := cs[i]!
    if let some qc := quote then
      if c == '\\' && i + 1 < cs.size then i := i + 2
      else
        if c == qc then quote := none
        i := i + 1
    else if c == '"' || c == '\'' then
      quote := some c; i := i + 1
    else if c == '(' then depth := depth + 1; i := i + 1
    else if c == ')' then depth := depth - 1; i := i + 1
    else if c == ':' && depth == 0 then
      colonIdx := some i
      break
    else
      i := i + 1
  if depth != 0 || quote.isSome then throw "unterminated token in container style() feature"
  match colonIdx with
  | none =>
    let prop := t
    let pcs := prop.toList.toArray
    let valid := match scanCssIdent pcs 0 with
      | some (_, stop) => stop == pcs.size && prop.startsWith "--" && prop.length >= 3
      | none => false
    if !valid then throw s!"non-custom or invalid style() feature {prop}"
    return .styleAtom prop none
  | some ci =>
    let prop := strTrim (charsSlice cs 0 ci)
    let pcs := prop.toList.toArray
    let valid := match scanCssIdent pcs 0 with
      | some (_, stop) => stop == pcs.size && prop.startsWith "--" && prop.length >= 3
      | none => false
    if !valid then throw s!"non-custom or invalid style() feature {prop}"
    let rawVal := strTrim (charsSlice cs (ci + 1) cs.size)
    let (valNoImp, imp) ← match splitImportant rawVal with
      | .ok p => pure p
      | .error why => throw why
    if imp then throw "!important is not allowed in container style() query"
    return .styleAtom prop (some valNoImp)

mutual
private partial def parseStyleInParens (raw : String) (depth : Nat) : Except String (Array ContainerQueryOp) := do
  if depth > 16 then throw "container style() condition nesting exceeds 16"
  let t := strTrim raw
  if !isSingleParenGroup t then throw s!"container style() term {t}"
  let inner := strTrim (strTake (strDrop t 1) (t.length - 2))
  if inner.isEmpty then throw "empty parenthesized container style() condition"
  let isCompound :=
    inner.startsWith "(" || startsWithNotKeyword inner ||
    (splitContainerKeyword inner "and").size > 1 || (splitContainerKeyword inner "or").size > 1
  if isCompound then
    parseStyleCondition inner (depth + 1)
  else
    return #[← parseStyleFeature inner]

private partial def parseStyleCondition (raw : String) (depth : Nat) : Except String (Array ContainerQueryOp) := do
  if depth > 16 then throw "container style() condition nesting exceeds 16"
  let q := strTrim raw
  if q.isEmpty then throw "empty container style() condition"
  let andParts := splitContainerKeyword q "and"
  let orParts := splitContainerKeyword q "or"
  if andParts.size > 1 && orParts.size > 1 then
    throw "mixed container style() and/or without parentheses"
  if andParts.size > 1 then
    let mut ops ← parseStyleInParens andParts[0]! (depth + 1)
    for i in [1:andParts.size] do
      let rhs ← parseStyleInParens andParts[i]! (depth + 1)
      ops := ops ++ rhs
      ops := ops.push .conjunction
    return ops
  if orParts.size > 1 then
    let mut ops ← parseStyleInParens orParts[0]! (depth + 1)
    for i in [1:orParts.size] do
      let rhs ← parseStyleInParens orParts[i]! (depth + 1)
      ops := ops ++ rhs
      ops := ops.push .disjunction
    return ops
  if startsWithNotKeyword q then
    let body := strTrim (strDrop q 3)
    let sub ← parseStyleInParens body (depth + 1)
    return sub.push .negate
  if isSingleParenGroup q then
    parseStyleInParens q (depth + 1)
  else
    return #[← parseStyleFeature q]
end

/-- If `raw` is a single `scroll-state(...)` functional notation call, return its trimmed inner string. -/
private def isScrollStateFuncCall (raw : String) : Option String := Id.run do
  let t := strTrim raw
  if t.length < 14 then return none
  if (strTake t 13).toLower != "scroll-state(" then return none
  let rest := strDrop t 12 -- starts with '('
  if !isSingleParenGroup rest then return none
  return some (strTrim (strTake (strDrop rest 1) (rest.length - 2)))

private def scrollStateFeatureCode (s : String) : Option UInt8 :=
  if s == "stuck" then some 1
  else if s == "snapped" then some 2
  else if s == "scrollable" then some 3
  else none

private def scrollStateValueCode (s : String) : Option UInt8 :=
  if s == "none" then some 1
  else if s == "top" then some 2
  else if s == "right" then some 3
  else if s == "bottom" then some 4
  else if s == "left" then some 5
  else if s == "block-start" then some 6
  else if s == "inline-start" then some 7
  else if s == "block-end" then some 8
  else if s == "inline-end" then some 9
  else if s == "x" then some 10
  else if s == "y" then some 11
  else if s == "inline" then some 12
  else if s == "block" then some 13
  else if s == "both" then some 14
  else none

/-- Parse a single `<scroll-state-feature>` (`stuck`, `stuck: top`, `snapped: y`, `scrollable: bottom`, etc.). -/
private def parseScrollStateFeature (raw : String) : Except String ContainerQueryOp := do
  let t := strTrim raw
  if t.isEmpty then throw "empty container scroll-state() feature"
  match t.splitOn ":" with
  | [featRaw] =>
    let feat := (strTrim featRaw).toLower
    let some fcode := scrollStateFeatureCode feat
      | throw s!"unsupported scroll-state() feature {feat}"
    return .scrollStateAtom fcode 0
  | [featRaw, valRaw] =>
    let feat := (strTrim featRaw).toLower
    let val := (strTrim valRaw).toLower
    let some fcode := scrollStateFeatureCode feat
      | throw s!"unsupported scroll-state() feature {feat}"
    let some vcode := scrollStateValueCode val
      | throw s!"unsupported scroll-state() value {val}"
    if !ContainerQueryOp.validScrollState fcode vcode then
      throw s!"invalid scroll-state() pair {feat}: {val}"
    return .scrollStateAtom fcode vcode
  | _ => throw s!"invalid scroll-state() feature syntax {t}"

mutual
private partial def parseScrollStateInParens (raw : String) (depth : Nat) : Except String (Array ContainerQueryOp) := do
  if depth > 16 then throw "container scroll-state() condition nesting exceeds 16"
  let t := strTrim raw
  if !isSingleParenGroup t then throw s!"container scroll-state() term {t}"
  let inner := strTrim (strTake (strDrop t 1) (t.length - 2))
  if inner.isEmpty then throw "empty parenthesized container scroll-state() condition"
  let isCompound :=
    inner.startsWith "(" || startsWithNotKeyword inner ||
    (splitContainerKeyword inner "and").size > 1 || (splitContainerKeyword inner "or").size > 1
  if isCompound then
    parseScrollStateCondition inner (depth + 1)
  else
    return #[← parseScrollStateFeature inner]

private partial def parseScrollStateCondition (raw : String) (depth : Nat) : Except String (Array ContainerQueryOp) := do
  if depth > 16 then throw "container scroll-state() condition nesting exceeds 16"
  let q := strTrim raw
  if q.isEmpty then throw "empty container scroll-state() condition"
  let andParts := splitContainerKeyword q "and"
  let orParts := splitContainerKeyword q "or"
  if andParts.size > 1 && orParts.size > 1 then
    throw "mixed container scroll-state() and/or without parentheses"
  if andParts.size > 1 then
    let mut ops ← parseScrollStateInParens andParts[0]! (depth + 1)
    for i in [1:andParts.size] do
      let rhs ← parseScrollStateInParens andParts[i]! (depth + 1)
      ops := ops ++ rhs
      ops := ops.push .conjunction
    return ops
  if orParts.size > 1 then
    let mut ops ← parseScrollStateInParens orParts[0]! (depth + 1)
    for i in [1:orParts.size] do
      let rhs ← parseScrollStateInParens orParts[i]! (depth + 1)
      ops := ops ++ rhs
      ops := ops.push .disjunction
    return ops
  if startsWithNotKeyword q then
    let body := strTrim (strDrop q 3)
    let sub ← parseScrollStateInParens body (depth + 1)
    return sub.push .negate
  if isSingleParenGroup q then
    parseScrollStateInParens q (depth + 1)
  else
    return #[← parseScrollStateFeature q]
end

mutual
private partial def parseContainerInParens (raw : String) (depth : Nat) : Except String (Array ContainerQueryOp) := do
  if depth > 16 then throw "container condition nesting exceeds 16"
  let t := strTrim raw
  if let some styleInner := isStyleFuncCall t then
    return ← parseStyleCondition styleInner (depth + 1)
  if let some ssInner := isScrollStateFuncCall t then
    return ← parseScrollStateCondition ssInner (depth + 1)
  if !isSingleParenGroup t then throw s!"container condition term {t}"
  let inner := strTrim (strTake (strDrop t 1) (t.length - 2))
  if inner.isEmpty then throw "empty parenthesized container condition"
  if let some styleInner := isStyleFuncCall inner then
    return ← parseStyleCondition styleInner (depth + 1)
  if let some ssInner := isScrollStateFuncCall inner then
    return ← parseScrollStateCondition ssInner (depth + 1)
  let isCompound :=
    inner.startsWith "(" || startsWithNotKeyword inner ||
    (splitContainerKeyword inner "and").size > 1 || (splitContainerKeyword inner "or").size > 1
  if isCompound then
    parseContainerCondition inner (depth + 1)
  else
    let atoms ← parseContainerFeature inner
    if atoms.isEmpty then throw "empty container feature"
    let mut ops : Array ContainerQueryOp := #[.atom atoms[0]!]
    for i in [1:atoms.size] do
      ops := ops.push (.atom atoms[i]!)
      ops := ops.push .conjunction
    return ops

private partial def parseContainerCondition (raw : String) (depth : Nat) : Except String (Array ContainerQueryOp) := do
  if depth > 16 then throw "container condition nesting exceeds 16"
  let q := strTrim raw
  if q.isEmpty then throw "empty container condition"
  let andParts := splitContainerKeyword q "and"
  let orParts := splitContainerKeyword q "or"
  if andParts.size > 1 && orParts.size > 1 then
    throw "mixed container and/or without parentheses"
  if andParts.size > 1 then
    let mut ops ← parseContainerInParens andParts[0]! (depth + 1)
    for i in [1:andParts.size] do
      let rhs ← parseContainerInParens andParts[i]! (depth + 1)
      ops := ops ++ rhs
      ops := ops.push .conjunction
    return ops
  if orParts.size > 1 then
    let mut ops ← parseContainerInParens orParts[0]! (depth + 1)
    for i in [1:orParts.size] do
      let rhs ← parseContainerInParens orParts[i]! (depth + 1)
      ops := ops ++ rhs
      ops := ops.push .disjunction
    return ops
  if startsWithNotKeyword q then
    let body := strTrim (strDrop q 3)
    let sub ← parseContainerInParens body (depth + 1)
    return sub.push .negate
  parseContainerInParens q (depth + 1)
end

private def parseContainerBranch (rawBranch : String) : Except String ContainerQueryBranch := do
  let q := strTrim rawBranch
  if q.isEmpty then throw "empty container condition"
  let cs := q.toList.toArray
  let mut i := 0
  while i < cs.size && !isCssWs cs[i]! && cs[i]! != '(' do i := i + 1
  let first := charsSlice cs 0 i
  let firstLower := first.toLower
  if !first.isEmpty && i < cs.size && cs[i]! == '(' &&
      firstLower != "not" && firstLower != "style" && firstLower != "scroll-state" then
    throw s!"{firstLower}() container query"
  let (name, rest) :=
    if first.isEmpty || firstLower == "not" ||
        ((firstLower == "style" || firstLower == "scroll-state") && i < cs.size && cs[i]! == '(') then
      (none, q)
    else
      (some first, strTrim (charsSlice cs i cs.size))
  if let some n := name then
    if containerNameReserved n || n.any (fun c => c == ')' || c == ':' || c == '"' || c == '\'') then
      throw s!"invalid container name {n}"
  if rest.isEmpty then throw "container name without condition"
  let ops ← parseContainerCondition rest 0
  let branch : ContainerQueryBranch := { name, ops }
  ContainerQueryGroup.validateBranch branch
  return branch

/-- Try to lower a single-branch conjunctive query (units px/rem/em) into the legacy
    LPCS flag 512 representation so existing fixtures stay byte-identical. -/
private def tryLowerSimpleContainerQuery (g : ContainerQueryGroup) : Option ContainerQuery := Id.run do
  if g.branches.size != 1 then return none
  let b := g.branches[0]!
  if b.ops.size == 2 then
    match b.ops[0]!, b.ops[1]! with
    | .atom a, .negate =>
      if a.unit <= 2 then
        let q : ContainerQuery := { name := b.name, atoms := #[negateContainerAtom a] }
        match q.validate with
        | .ok _ => return some q
        | .error _ => return none
      else return none
    | _, _ => pure ()
  let mut atoms : Array ContainerAtom := #[]
  for op in b.ops do
    match op with
    | .atom a =>
      if a.unit > 2 then return none
      atoms := atoms.push a
    | .conjunction => pure ()
    | .negate | .disjunction | .styleAtom _ _ | .scrollStateAtom _ _ => return none
  let q : ContainerQuery := { name := b.name, atoms }
  match q.validate with
  | .ok _ => return some q
  | .error _ => return none

/-- Parse an `@container` prelude into either a legacy flag-512 `ContainerQuery`
    or an extended flag-2048/16384/32768 `ContainerQueryGroup` (`or`, comma lists, nested
    parentheses, compound `not`, `ch`/`rch` units, `style()`, and `scroll-state()` queries). -/
def parseContainerPrelude (prel : String) : Except String (Sum ContainerQuery ContainerQueryGroup) := do
  let q := cleanDeclValue prel false
  if q.isEmpty then throw "empty container condition"
  let rawBranches := splitTop q ','
  let mut branches : Array ContainerQueryBranch := #[]
  for rb in rawBranches do
    branches := branches.push (← parseContainerBranch rb)
  let group : ContainerQueryGroup := { branches }
  group.validate
  match tryLowerSimpleContainerQuery group with
  | some simple => return .inl simple
  | none => return .inr group

/-! ## `@keyframes` Stop Parsing -/

/-- At-rule names lowered into the LPCS v1 keyframes table (standard plus legacy vendor prefixes). -/
def keyframesAtNames : Array String := #["keyframes", "-webkit-keyframes", "-moz-keyframes", "-o-keyframes"]

/-- Parse a keyframe selector (`from`, `to`, `<percentage>`) into an offset in `[0, 1]`. -/
private def keyframeSelectorOffset? (tok : String) : Option Float :=
  let t := (strTrim tok).toLower
  if t == "from" then some 0.0
  else if t == "to" then some 1.0
  else if t.endsWith "%" then
    match parseCssFloat? (strTake t (t.length - 1)) with
    | some p => if 0.0 <= p && p <= 100.0 then some (p / 100.0) else none
    | none => none
  else none

/-- Parse `@keyframes` / `@-webkit-keyframes` block into sorted IEEE-754 `f32`-quantized stops.

    CSS Animations 1 rules applied here: a keyframe block whose selector list contains any invalid
    selector is ignored as a whole; `!important` declarations inside keyframes are ignored; a
    `<custom-ident>` name may not be `none` or a CSS-wide keyword (quoted `<string>` names may).
    Blocks sharing an offset merge into one stop in source order (later declarations follow earlier). -/
def parseKeyframesAt (namePrel : String) (rawOpt : Option String) (path : String) : Option NativeKeyframes := Id.run do
  let mut kName := strTrim namePrel
  let mut quoted := false
  if kName.length >= 2 then
    let cs := kName.toList.toArray
    let f := cs[0]!
    let l := cs[cs.size - 1]!
    if (f == '"' || f == '\'') && f == l then
      kName := charsSlice cs 1 (cs.size - 1)
      quoted := true
  if !quoted then
    kName := cssUnescape kName
    let lower := kName.toLower
    if lower == "none" || lower == "initial" || lower == "inherit" || lower == "unset" ||
       lower == "revert" || lower == "revert-layer" || lower == "default" then
      return none
  let raw := strTrim (rawOpt.getD "")
  if kName.isEmpty || raw.length < 2 || !raw.startsWith "{" || !raw.endsWith "}" then
    return none
  let innerSrc := strTake (strDrop raw 1) (raw.length - 2)
  let .ok innerNodes := parseCss innerSrc path
    | return none
  let mut buckets : Array (Float × Array NativeDecl) := #[]
  for node in innerNodes do
    match node with
    | .style sel decls _ _ =>
      let nDecls := (decls.filter (fun d => !d.important)).map fun d =>
        ({ prop := d.prop, value := d.value, important := false } : NativeDecl)
      let offs := (splitTop sel ',').map keyframeSelectorOffset?
      -- An invalid keyframe selector invalidates the whole keyframe block (CSS Animations 1 §3)
      if offs.isEmpty || offs.any (·.isNone) then
        continue
      for offOpt in offs do
        if let some off := offOpt then
          let fo := Ffi.f32Round off
          let foBits := Ffi.f32ToBits fo
          match buckets.findIdx? (fun (k, _) => Ffi.f32ToBits k == foBits) with
          | some idx =>
            let (k, cur) := buckets[idx]!
            buckets := buckets.set! idx (k, cur ++ nDecls)
          | none =>
            buckets := buckets.push (fo, nDecls)
    | _ => pure ()
  if buckets.isEmpty then
    return none
  let sorted := buckets.qsort fun a b => a.1 < b.1
  let stops := sorted.map fun (off, ds) => ({ offset := off, decls := ds } : KeyframeStop)
  return some { name := kName, stops, origin := "" }

/-! ## Global & Local Sheet Loaders -/

def parseGlobal (src : String) (path : String) (packageName : String := "")
    (orderKey : Nat × String := (0, "")) (kind : String := "global") : Except CliError Sheet := do
  let nodes ← parseCss src path
  return {
    path
    kind
    nodes
    canonical := ""
    exports := #[]
    packageName
    orderKey
  }

private partial def scopeNodes (nodes : Array CssNode) (pref h6 : String)
    (exportsRef : Array (String × String)) : Array CssNode × Array (String × String) := Id.run do
  let mut ex := exportsRef
  let mut out : Array CssNode := Array.mkEmpty nodes.size
  for node in nodes do
    match node with
    | .style sel decls l c =>
      -- First discover all local names in selector so `exports` preserves first-seen order
      let (_, seen) := scopeSelectorCore sel (fun name => some s!"{pref}_{name}_{h6}")
      for nm in seen do
        if !ex.any (fun (k, _) => k == nm) then
          ex := ex.push (nm, s!"{pref}_{nm}_{h6}")
      let (scopedSel, _) := scopeSelectorCore sel (fun name => some s!"{pref}_{name}_{h6}")
      out := out.push (.style scopedSel decls l c)
    | .atRule name prel (some kids) decls raw l c =>
      let (scopedKids, ex') := scopeNodes kids pref h6 ex
      ex := ex'
      out := out.push (.atRule name prel (some scopedKids) decls raw l c)
    | other =>
      out := out.push other
  return (out, ex)

def parseLocal (src : String) (path : String) (relPosix : String) (prefixName : String := "")
    (packageName : String := "") (orderKey : Nat × String := (0, "")) : Except CliError Sheet := do
  let nodes ← parseCss src path
  let canonical := if packageName.isEmpty then relPosix else s!"{packageName}/{relPosix}"
  let h6 := hash6 canonical
  let pref :=
    if prefixName.isEmpty then modulePrefix (stripCssExt relPosix)
    else modulePrefix (stripCssExt prefixName)
  let (scopedNodes, exports) := scopeNodes nodes pref h6 #[]
  return {
    path
    kind := "local"
    nodes := scopedNodes
    canonical
    exports
    packageName
    orderKey
  }

def loadGlobal (path : System.FilePath) (packageName : String := "")
    (orderKey : Nat × String := (0, "")) (displayPath : String := "") : IO (Except CliError Sheet) := do
  let pStr := if displayPath.isEmpty then path.toString else displayPath
  try
    let src ← IO.FS.readFile path
    return parseGlobal src pStr packageName orderKey
  catch e =>
    return .error (.cssError pStr 1 1 e.toString)

def loadLocal (path : System.FilePath) (relPosix : String) (prefixName : String := "")
    (packageName : String := "") (orderKey : Nat × String := (0, ""))
    (displayPath : String := "") : IO (Except CliError Sheet) := do
  let pStr := if displayPath.isEmpty then path.toString else displayPath
  try
    let src ← IO.FS.readFile path
    return parseLocal src pStr relPosix prefixName packageName orderKey
  catch e =>
    return .error (.cssError pStr 1 1 e.toString)

/-! ## Global Classes & Custom Property / Theme Color Discovery -/

private partial def collectGlobalClassesNodes (shPath : String) (nodes : Array CssNode)
    (acc : Array (String × (String × Nat × Nat))) : Array (String × (String × Nat × Nat)) := Id.run do
  let mut out := acc
  for n in nodes do
    match n with
    | .style sel _ l c =>
      -- Discover classes inside functional selectors too; attribute strings and
      -- escaped punctuation are opaque to the shared selector scanner.
      let (_, names) := scopeSelectorCore sel (fun _ => none)
      for cls in names do
        if !out.any (fun (k, _) => k == cls) then
          out := out.push (cls, (shPath, l, c))
    | .atRule _ _ (some kids) _ _ _ _ =>
      out := collectGlobalClassesNodes shPath kids out
    | _ => pure ()
  return out

/-- All classes defined in `kind == "global"` sheets with first-seen `(path, line, col)`. -/
def globalClasses (sheets : Array Sheet) : Array (String × (String × Nat × Nat)) := Id.run do
  let mut out : Array (String × (String × Nat × Nat)) := #[]
  for sh in sheets do
    if sh.kind == "global" then
      out := collectGlobalClassesNodes sh.path sh.nodes out
  return out

private partial def collectCustomPropsNodes (nodes : Array CssNode) (acc : Array String) : Array String := Id.run do
  let mut out := acc
  for n in nodes do
    match n with
    | .style _ decls _ _ =>
      for d in decls do
        if d.prop.startsWith "--" && !out.contains d.prop then
          out := out.push d.prop
    | .atRule _ _ kidsOpt declsOpt _ _ _ =>
      if let some kids := kidsOpt then
        out := collectCustomPropsNodes kids out
      if let some decls := declsOpt then
        for d in decls do
          if d.prop.startsWith "--" && !out.contains d.prop then
            out := out.push d.prop
  return out

/-- All `--*` custom property names declared in global sheets, in first-seen order. -/
def customProperties (sheets : Array Sheet) : Array String := Id.run do
  let mut out : Array String := #[]
  for sh in sheets do
    if sh.kind == "global" then
      out := collectCustomPropsNodes sh.nodes out
  return out

/-- Extract `<name>` for every `--color-<name>` custom property in global sheets (`:root`/`html`/`body`/`@theme`, etc.). -/
def themeColors (sheets : Array Sheet) : Array String := Id.run do
  let props := customProperties sheets
  let mut colors : Array String := #[]
  for p in props do
    if p.startsWith "--color-" then
      let cname := strDrop p 8
      if !cname.isEmpty && !colors.contains cname then
        colors := colors.push cname
  return colors

/-! ## CSS Conditional Rules supports boolean grammar -/

private structure SupportsToken where
  atom : Bool
  raw : String
  deriving Inhabited

private def supportsBalancedEnd (cs : Array Char) (start : Nat) : Except String Nat := Id.run do
  let mut stack : Array Char := #[]
  let mut i := start
  while i < cs.size do
    let c := cs[i]!
    if c == '\\' then
      i := scanEscapeEnd cs i
      continue
    if c == '"' || c == '\'' then
      let q := c
      i := i + 1
      let mut closed := false
      while i < cs.size do
        if cs[i]! == '\\' then
          if i + 2 < cs.size && cs[i + 1]! == '\r' && cs[i + 2]! == '\n' then i := i + 3
          else i := scanEscapeEnd cs i
        else if cs[i]! == '\n' || cs[i]! == '\r' || cs[i]! == '\x0c' then
          return .error "newline in supports string"
        else if cs[i]! == q then
          i := i + 1
          closed := true
          break
        else i := i + 1
      if !closed then return .error "unterminated supports string"
      continue
    if c == '(' || c == '[' || c == '{' then
      stack := stack.push c
      if stack.size > 64 then return .error "supports nesting exceeds 64"
    else if c == ')' || c == ']' || c == '}' then
      let expected := if c == ')' then '(' else if c == ']' then '[' else '{'
      if stack.isEmpty || stack[stack.size - 1]! != expected then
        return .error "mismatched supports delimiter"
      stack := stack.pop
      if stack.isEmpty then return .ok (i + 1)
    i := i + 1
  return .error "unclosed supports expression"

private def supportsTokens (raw : String) : Except String (Array SupportsToken) := do
  let cs := raw.toList.toArray
  let mut i := 0
  let mut out := #[]
  while i < cs.size do
    if isCssWs cs[i]! then
      i := i + 1
      continue
    let start := i
    if cs[i]! == '(' then
      i ← supportsBalancedEnd cs i
      out := out.push { atom := true, raw := charsSlice cs start i }
    else
      let some (name, afterName) := scanCssIdent cs i
        | throw "expected parenthesized supports query"
      i := afterName
      if i < cs.size && cs[i]! == '(' then
        i ← supportsBalancedEnd cs i
        out := out.push { atom := true, raw := charsSlice cs start i }
      else
        out := out.push { atom := false, raw := (cssUnescape name).toLower }
    if out.size > 512 then throw "supports expression exceeds token budget"
  return out

mutual
private partial def parseSupportsCondition (raw : String) (depth : Nat) : Except String (Array NativeSupportsOp) := do
  if depth > 64 then throw "supports nesting exceeds 64"
  let tokens ← supportsTokens raw
  if tokens.isEmpty then throw "empty supports condition"
  if !tokens[0]!.atom && tokens[0]!.raw == "not" then
    if tokens.size != 2 || !tokens[1]!.atom then throw "NOT requires one supports-in-parens"
    return (← parseSupportsAtom tokens[1]!.raw depth) |>.push .negate
  if !tokens[0]!.atom then throw "expected supports-in-parens"
  let mut ops ← parseSupportsAtom tokens[0]!.raw depth
  let mut operator := ""
  let mut i := 1
  while i < tokens.size do
    let token := tokens[i]!
    if token.atom || (token.raw != "and" && token.raw != "or") then
      throw "expected AND or OR in supports condition"
    if !operator.isEmpty && token.raw != operator then
      throw "mixed AND/OR requires parentheses"
    operator := token.raw
    if i + 1 >= tokens.size || !tokens[i + 1]!.atom then
      throw "missing supports-in-parens after boolean operator"
    ops := ops ++ (← parseSupportsAtom tokens[i + 1]!.raw depth)
    ops := ops.push (if operator == "and" then .conjunction else .disjunction)
    if ops.size > 256 then throw "supports program exceeds 256 instructions"
    i := i + 2
  return ops

private partial def parseSupportsAtom (raw : String) (depth : Nat) : Except String (Array NativeSupportsOp) := do
  if depth > 64 then throw "supports nesting exceeds 64"
  if raw.startsWith "(" then
    let inner := strTrim (strTake (strDrop raw 1) (raw.length - 2))
    let pieces := splitTop inner ':'
    if pieces.size >= 2 then
      let propertyRaw := strTrim pieces[0]!
      let cs := propertyRaw.toList.toArray
      let some (_, stop) := scanCssIdent cs 0
        | throw "invalid supports declaration property"
      if stop != cs.size then throw "invalid supports declaration property"
      let valueRaw := strTrim (":".intercalate (pieces.extract 1 pieces.size).toList)
      if (splitTop valueRaw ';').size > 1 then throw "semicolon in supports declaration"
      let (value, _) ← splitImportant valueRaw
      let property := cssUnescape propertyRaw
      return #[.declaration (if property.startsWith "--" then property else property.toLower) value]
    match parseSupportsCondition inner (depth + 1) with
    | .ok ops => return ops
    | .error why =>
      -- Unknown future parenthesized feature syntax starts with an identifier.
      -- Boolean syntax errors remain errors, not unconditional or negatable unknowns.
      let cs := inner.toList.toArray
      if let some (name, _) := scanCssIdent cs 0 then
        if !#["not", "and", "or"].contains (cssUnescape name).toLower then
          return #[.generalEnclosed raw]
      throw why
  let cs := raw.toList.toArray
  let some (name, _) := scanCssIdent cs 0
    | throw "invalid supports function"
  let normalized := (cssUnescape name).toLower
  if #["selector", "font-tech", "font-format"].contains normalized then
    return #[.opaque raw]
  return #[.generalEnclosed raw]
end

/-- Postfix program with no assumed native capabilities. Invalid grammar stays gated. -/
def parseSupports (raw : String) : Except String (Array NativeSupportsOp) := do
  let ops ← parseSupportsCondition (cleanDeclValue raw false) 0
  NativeSupportsOp.validate ops
  return ops

private def supportsAnd (a b : Array NativeSupportsOp) : Array NativeSupportsOp :=
  if a.isEmpty then b else if b.isEmpty then a else (a ++ b).push .conjunction

/-! ## Cascade Level 5 Layer Tree & Flattening -/

private inductive LayerTree where
  | node (name : String) (kids : Array LayerTree)
  deriving Inhabited

private partial def insertLayerPath (kids : Array LayerTree) (parts : List String) : Array LayerTree :=
  match parts with
  | [] => kids
  | hd :: tl =>
    match kids.findIdx? (fun (.node nm _) => nm == hd) with
    | some idx =>
      let (.node nm subKids) := kids[idx]!
      kids.set! idx (.node nm (insertLayerPath subKids tl))
    | none =>
      kids.push (.node hd (insertLayerPath #[] tl))

private partial def postOrderLayers (kids : Array LayerTree) (pref : Array String)
    (acc : Array (Array String)) : Array (Array String) := Id.run do
  let mut out := acc
  for (.node nm subKids) in kids do
    let nextPref := pref.push nm
    out := postOrderLayers subKids nextPref out
    out := out.push nextPref
  return out

structure FlattenResult where
  rules : Array NativeRule
  registrations : Array NativeRegistration := #[]
  keyframes : Array NativeKeyframes
  fontFaces : Array NativeFontFace := #[]
  counterStyles : Array NativeCounterStyle := #[]
  positionTries : Array NativePositionTry := #[]
  fontFeatureValues : Array NativeFontFeatureValues := #[]
  fontPaletteValues : Array NativeFontPaletteValues := #[]
  viewTransitionRules : Array NativeViewTransitionRule := #[]
  theme : Array (String × String)
  skipped : Array SkippedItem
  layers : Array String
  deriving Repr, Inhabited

private structure PendingCounterStyle where
  name : String
  layer : Option (Array String)
  media : MediaCond
  supports : Array NativeSupportsOp := #[]
  descriptors : Array NativeDecl
  origin : String
  sourceOrder : Nat

private structure PendingPositionTry where
  name : String
  layer : Option (Array String)
  media : MediaCond
  supports : Array NativeSupportsOp := #[]
  descriptors : Array NativeDecl
  origin : String
  sourceOrder : Nat

private structure PendingFontFeatureValues where
  families : String
  layer : Option (Array String)
  media : MediaCond
  supports : Array NativeSupportsOp := #[]
  entries : Array NativeFontFeatureEntry
  origin : String
  sourceOrder : Nat

private structure PendingFontPaletteValues where
  name : String
  layer : Option (Array String)
  media : MediaCond
  supports : Array NativeSupportsOp := #[]
  descriptors : Array NativeDecl
  origin : String
  sourceOrder : Nat

private structure PendingViewTransitionRule where
  layer : Option (Array String)
  media : MediaCond
  supports : Array NativeSupportsOp := #[]
  descriptors : Array NativeDecl
  origin : String
  sourceOrder : Nat

private structure PendingRule where
  supports : Array NativeSupportsOp := #[]
  containers : Array ContainerQuery := #[]
  extContainers : Array ContainerQueryGroup := #[]
  scopes : Array NativeScope := #[]
  isStartingStyle : Bool := false
  layer : Option (Array String)
  media : MediaCond
  selector : String
  decls : Array CssDecl
  line : Nat
  col : Nat
  sheetPath : String

private structure WalkEnv where
  layerRoots : Array LayerTree := #[]
  anonCount : Nat := 0
  pending : Array PendingRule := #[]
  registrations : Array NativeRegistration := #[]
  keyframes : Array NativeKeyframes := #[]
  fontFaces : Array NativeFontFace := #[]
  pendingCounterStyles : Array PendingCounterStyle := #[]
  pendingPositionTries : Array PendingPositionTry := #[]
  pendingFontFeatureValues : Array PendingFontFeatureValues := #[]
  pendingFontPaletteValues : Array PendingFontPaletteValues := #[]
  pendingViewTransitionRules : Array PendingViewTransitionRule := #[]
  theme : Array (String × String) := #[]
  skipped : Array SkippedItem := #[]

private def skipScopeWsComments (cs : Array Char) (start : Nat) : Except String Nat := do
  let n := cs.size
  let mut i := start
  while i < n do
    if isCssWs cs[i]! then
      i := i + 1
    else if cs[i]! == '/' && i + 1 < n && cs[i + 1]! == '*' then
      match findCommentEnd cs (i + 2) with
      | some k => i := k + 2
      | none => throw "unterminated comment in @scope prelude"
    else
      break
  return i

private def scanScopeParenGroup (cs : Array Char) (start : Nat) : Except String (String × Nat) := do
  let n := cs.size
  if start >= n || cs[start]! != '(' then throw "expected '(' in @scope prelude"
  let mut i := start + 1
  let mut depth : Nat := 1
  while i < n && depth > 0 do
    let c := cs[i]!
    if c == '\\' then
      i := scanEscapeEnd cs i
    else if c == '"' || c == '\'' then
      let q := c
      i := i + 1
      while i < n && cs[i]! != q do
        i := if cs[i]! == '\\' then scanEscapeEnd cs i else i + 1
      if i >= n then throw "unterminated string in @scope prelude"
      i := i + 1
    else if c == '/' && i + 1 < n && cs[i + 1]! == '*' then
      match findCommentEnd cs (i + 2) with
      | some k => i := k + 2
      | none => throw "unterminated comment in @scope prelude"
    else
      if c == '(' then depth := depth + 1
      else if c == ')' then depth := depth - 1
      i := i + 1
  if depth != 0 then throw "unclosed '(' in @scope prelude"
  return (charsSlice cs (start + 1) (i - 1), i)

private def compileScopeSelectorList (raw : String) (rewriteRelative : Bool) (label : String) :
    Except String (Array (Array ChainCompound)) := do
  let trimmed := strTrim raw
  if trimmed.isEmpty then throw s!"empty @scope {label} selector"
  let parts := splitTop trimmed ','
  if parts.isEmpty then throw s!"empty @scope {label} selector"
  if parts.size > NativeScope.maxBranches then throw s!"@scope {label} selector exceeds 64 branches"
  let mut out : Array (Array ChainCompound) := Array.mkEmpty parts.size
  for p in parts do
    let t := strTrim p
    if t.isEmpty then throw s!"empty branch in @scope {label} selector"
    let eff := if rewriteRelative then scopeRewriteSingleSelector t else t
    let ch ← nativeChainResult eff
    let _ ← NativeSelector.validateChain ch 1 false 0
    out := out.push ch
  return out

/-- Parse CSS Cascade Level 6 `@scope [(<start>)] [to (<end>)]` prelude.
    Both selector lists are unforgiving: any invalid branch rejects the entire `@scope`. -/
private def parseScopePrelude (prel : String) (inOuterScope : Bool) : Except String NativeScope := do
  let cs := prel.toList.toArray
  let n := cs.size
  let mut i ← skipScopeWsComments cs 0
  let mut rootRaw : Option String := none
  let mut limitRaw : Option String := none
  if i < n && cs[i]! == '(' then
    let (inner, nextI) ← scanScopeParenGroup cs i
    rootRaw := some inner
    i ← skipScopeWsComments cs nextI
  if i < n then
    if i + 2 <= n && (charsSlice cs i (i + 2)).toLower == "to" &&
       (i + 2 == n || !isCssIdentChar cs[i + 2]!) then
      i ← skipScopeWsComments cs (i + 2)
      let (limInner, nextI) ← scanScopeParenGroup cs i
      limitRaw := some limInner
      i ← skipScopeWsComments cs nextI
    else
      throw s!"unexpected token in @scope prelude '{prel}'"
  if i != n then
    throw s!"unexpected trailing tokens in @scope prelude '{prel}'"
  let rootBranches ← match rootRaw with
    | none => pure #[]
    | some rStr => compileScopeSelectorList rStr inOuterScope "start"
  let limitBranches ← match limitRaw with
    | none => pure #[]
    | some lStr => compileScopeSelectorList lStr true "limit"
  let sc : NativeScope := { rootBranches, limitBranches }
  sc.validate
  return sc

private def declareLayerInEnv (env : WalkEnv) (cur : Array String) (rawName : String) : WalkEnv × Array String :=
  let parts := (rawName.splitOn ".").filter (fun s => !s.isEmpty)
  let full := cur ++ parts.toArray
  ({ env with layerRoots := insertLayerPath env.layerRoots full.toList }, full)

private def declareAnonInEnv (env : WalkEnv) (cur : Array String) : WalkEnv × Array String :=
  let idx := env.anonCount + 1
  let anonName := s!"<anonymous-{idx}>"
  let full := cur.push anonName
  ({ env with anonCount := idx, layerRoots := insertLayerPath env.layerRoots full.toList }, full)

private def recordThemeDecl (theme : Array (String × String)) (prop val : String) : Array (String × String) :=
  match theme.findIdx? (fun (k, _) => k == prop) with
  | some i => theme.set! i (prop, val)
  | none => theme.push (prop, val)

private def isUnconditionalMedia (m : MediaCond) : Bool :=
  m.min.isNone && m.max.isNone && m.minHeight.isNone && m.maxHeight.isNone &&
  m.minAspect.isNone && m.maxAspect.isNone && !m.portrait && !m.landscape && !m.dark && !m.light && !m.hover && m.requirements == 0

private def isRootLikeSelector (sel : String) : Bool :=
  (splitTop sel ',').any fun s =>
    let t := (strTrim s).toLower
    t == ":root" || t == "html" || t == "body"

private partial def walkSheetNodes (nodes : Array CssNode) (sh : Sheet)
    (layer : Option (Array String)) (media : MediaCond) (supports : Array NativeSupportsOp)
    (containers : Array ContainerQuery) (extContainers : Array ContainerQueryGroup)
    (scopes : Array NativeScope) (inStartingStyle : Bool)
    (env0 : WalkEnv) : WalkEnv := Id.run do
  let mut env := env0
  let unconditional := !inStartingStyle && supports.isEmpty && isUnconditionalMedia media && containers.isEmpty && extContainers.isEmpty && scopes.isEmpty
  for n in nodes do
    match n with
    | .style sel decls l c =>
      if unconditional && isRootLikeSelector sel then
        for d in decls do
          if d.prop.startsWith "--" then
            env := { env with theme := recordThemeDecl env.theme d.prop d.value }
      env := { env with pending := env.pending.push {
        layer, media, supports, containers, extContainers, scopes, isStartingStyle := inStartingStyle,
        selector := sel, decls, line := l, col := c, sheetPath := sh.path
      } }
    | .atRule name prel kidsOpt declsOpt rawOpt l c =>
      let atPos := s!"{sh.path}:{l}:{c}"
      if name == "layer" then
        let requested := (splitTop prel ',').map fun nm =>
          (layer.getD #[]) ++ ((nm.splitOn ".").filter (fun s => !s.isEmpty)).toArray
        let established := postOrderLayers env.layerRoots #[] #[]
        if !unconditional && (prel.isEmpty || requested.any (fun p => !established.contains p)) then
          env := { env with skipped := env.skipped.push {
            atPos := atPos
            what := s!"@layer {prel}"
            reason := "conditional layer establishment not modeled; native block omitted, kept for web" } }
          continue
        match kidsOpt with
        | none =>
          for nm in splitTop prel ',' do
            if !nm.isEmpty then
              let (env', _) := declareLayerInEnv env (layer.getD #[]) nm
              env := env'
        | some kids =>
          let (env', path) :=
            if prel.isEmpty then declareAnonInEnv env (layer.getD #[])
            else declareLayerInEnv env (layer.getD #[]) prel
          env := walkSheetNodes kids sh (some path) media supports containers extContainers scopes inStartingStyle env'
      else if name == "media" then
        let kids := kidsOpt.getD #[]
        let alts := parseMediaAlts prel
        if alts.isEmpty || alts.any (·.isNone) then
          env := { env with skipped := env.skipped.push {
            atPos, what := s!"@media {prel}"
            reason := "media query not modeled natively (rules kept for web)"
          } }
        for altOpt in alts do
          if let some a := altOpt then
            env := walkSheetNodes kids sh layer (mediaAnd media a) supports containers extContainers scopes inStartingStyle env
      else if name == "supports" then
        match parseSupports prel with
        | .error why =>
          env := { env with skipped := env.skipped.push {
            atPos := atPos
            what := s!"@supports {prel}"
            reason := s!"invalid or over-budget supports condition: {why} (kept for web)" } }
        | .ok guard =>
          let combined := supportsAnd supports guard
          match NativeSupportsOp.validate combined with
          | .error why =>
            env := { env with skipped := env.skipped.push {
              atPos := atPos
              what := s!"@supports {prel}"
              reason := why } }
          | .ok _ =>
            for op in guard do
              match op with
              | .opaque raw =>
                env := { env with skipped := env.skipped.push {
                  atPos := atPos
                  what := s!"@supports {raw}"
                  reason := "recognized supports query retained as unknown; native evaluation incomplete" } }
              | _ => pure ()
            env := walkSheetNodes (kidsOpt.getD #[]) sh layer media combined containers extContainers scopes inStartingStyle env
      else if name == "property" then
        let ds := declsOpt.getD #[]
        -- These descriptors are scalar metadata; preserve legacy surrounding trivia handling.
        -- The initial-value below remains a token-preserving declaration value.
        let syntaxRaw := cleanDeclValue ((ds.find? (·.prop == "syntax")).map (·.value) |>.getD "") false
        let inherits := cleanDeclValue ((ds.find? (·.prop == "inherits")).map (·.value) |>.getD "") false
        let initialValue := (ds.find? (·.prop == "initial-value")).map (·.value)
        let syntaxCs := syntaxRaw.toList.toArray
        let quoted := syntaxCs.size >= 2 &&
          ((syntaxCs[0]! == '"' && syntaxCs[syntaxCs.size - 1]! == '"') ||
           (syntaxCs[0]! == '\'' && syntaxCs[syntaxCs.size - 1]! == '\''))
        let nameCs := prel.toList.toArray
        let validName := match scanCssIdent nameCs 0 with
          | some (_, stop) => stop == nameCs.size && prel.startsWith "--" && prel.length > 2
          | none => false
        if validName && unconditional then
          let syntaxValue := if quoted then cssUnescape (charsSlice syntaxCs 1 (syntaxCs.size - 1)) else "*"
          let registration : NativeRegistration := {
            name := cssUnescape prel
            «syntax» := if syntaxValue.isEmpty then "*" else syntaxValue
            inherits := inherits == "true"
            initialValue := initialValue
            descriptors := some (ds.map fun d => ({prop := d.prop, value := d.value, important := d.important} : NativeDecl)) }
          -- Admission needs both complete descriptor order and earlier rules.
          env := { env with registrations := env.registrations.push registration }
        else
          env := { env with skipped := env.skipped.push {
            atPos, what := s!"@property {prel}",
            reason := "invalid name or conditional property registration (kept for web)" } }
      else if name == "container" && kidsOpt.isSome then
        match parseContainerPrelude prel with
        | .error why =>
          env := { env with skipped := env.skipped.push {
            atPos, what := s!"@container {prel}"
            reason := s!"container query not modeled natively: {why} (rules kept for web)" } }
        | .ok parsed =>
          if containers.size + extContainers.size >= ContainerQuery.maxQueries then
            env := { env with skipped := env.skipped.push {
              atPos, what := s!"@container {prel}"
              reason := "container query nesting exceeds native bound (kept for web)" } }
          else
            match parsed with
            | .inl query =>
              env := walkSheetNodes (kidsOpt.getD #[]) sh layer media supports (containers.push query) extContainers scopes inStartingStyle env
            | .inr group =>
              env := walkSheetNodes (kidsOpt.getD #[]) sh layer media supports containers (extContainers.push group) scopes inStartingStyle env
      else if name == "scope" && kidsOpt.isSome then
        if scopes.size >= NativeScope.maxDepth then
          env := { env with skipped := env.skipped.push {
            atPos, what := s!"@scope {prel}"
            reason := "scope nesting exceeds native bound (kept for web)" } }
        else
          match parseScopePrelude prel (!scopes.isEmpty) with
          | .error why =>
            env := { env with skipped := env.skipped.push {
              atPos, what := if prel.isEmpty then "@scope" else s!"@scope {prel}"
              reason := s!"@scope not modeled natively: {why} (rules kept for web)" } }
          | .ok sc =>
            env := walkSheetNodes (kidsOpt.getD #[]) sh layer media supports containers extContainers (scopes.push sc) inStartingStyle env
      else if name == "starting-style" && kidsOpt.isSome then
        if !prel.isEmpty then
          env := { env with skipped := env.skipped.push {
            atPos, what := s!"@starting-style {prel}"
            reason := "invalid non-empty @starting-style prelude (ignored per CSS Transitions 2)" } }
        else
          env := walkSheetNodes (kidsOpt.getD #[]) sh layer media supports containers extContainers scopes true env
      else if name == "font-feature-values" && kidsOpt.isSome then
        if !containers.isEmpty || !extContainers.isEmpty || !scopes.isEmpty then
          env := { env with skipped := env.skipped.push {
            atPos, what := s!"@font-feature-values {prel}",
            reason := "invalid @font-feature-values container/scope nesting (kept for web)"
          } }
        else if let some kids := kidsOpt then
          let trimmedFam := prel.trimAscii.toString
          if !trimmedFam.isEmpty then
            let mut entries : Array NativeFontFeatureEntry := #[]
            for kid in kids do
              match kid with
              | .atRule childName childPrel none (some childDecls) _ _ _ =>
                if childPrel.trimAscii.toString.isEmpty then
                  let kindOpt : Option UInt8 :=
                    match childName with
                    | "stylistic" => some 1
                    | "styleset" => some 2
                    | "character-variant" => some 3
                    | "swash" => some 4
                    | "ornaments" => some 5
                    | "annotation" => some 6
                    | _ => none
                  if let some kind := kindOpt then
                    for d in childDecls do
                      if !d.important && !d.prop.isEmpty then
                        let parts := (d.value.splitOn " ").filter (fun s => !s.isEmpty)
                        let mut ints : Array String := #[]
                        let mut allOk := !parts.isEmpty
                        for p in parts do
                          let s := p.trimAscii.toString
                          let sNoPlus := if s.startsWith "+" then (s.drop 1).toString else s
                          let cs := sNoPlus.toList
                          if cs.isEmpty || !(cs.all (fun ch => ch >= '0' && ch <= '9')) then
                            allOk := false
                          else
                            ints := ints.push sNoPlus
                        let countOk :=
                          if kind == 2 then ints.size >= 1
                          else if kind == 3 then ints.size == 1 || ints.size == 2
                          else ints.size == 1
                        if allOk && countOk then
                          entries := entries.push {
                            kind
                            name := d.prop
                            value := " ".intercalate ints.toList
                          }
              | _ => pure ()
            if !entries.isEmpty then
              env := { env with pendingFontFeatureValues := env.pendingFontFeatureValues.push {
                families := trimmedFam
                layer
                media
                supports
                entries
                origin := atPos
                sourceOrder := env.pendingFontFeatureValues.size
              } }
      else if kidsOpt.isSome then
        env := { env with skipped := env.skipped.push {
          atPos, what := s!"@{name} {prel}"
          reason := "at-rule not modeled natively (kept for web)"
        } }
      else if keyframesAtNames.contains name then
        if !unconditional then
          env := { env with skipped := env.skipped.push {
            atPos := atPos
            what := s!"@{name} {prel}"
            reason := "conditional keyframes not modeled (kept for web)" } }
          continue
        match parseKeyframesAt prel rawOpt sh.path with
        | some kf =>
          let kfWithOrigin := { kf with origin := atPos }
          -- Override any earlier @keyframes with the same name while keeping cascade position
          let filtered := env.keyframes.filter (fun prev => prev.name != kfWithOrigin.name)
          env := { env with keyframes := filtered.push kfWithOrigin }
        | none =>
          env := { env with skipped := env.skipped.push {
            atPos, what := s!"@{name} {prel}"
            reason := "empty or malformed @keyframes"
          } }
      else if name == "font-face" then
        let decls := declsOpt.getD #[]
        if !prel.isEmpty || !containers.isEmpty || !extContainers.isEmpty || !scopes.isEmpty then
          env := { env with skipped := env.skipped.push {
            atPos, what := if prel.isEmpty then "@font-face" else s!"@font-face {prel}",
            reason := "invalid @font-face prelude or container scope (kept for web)"
          } }
        else
          -- CSS Fonts Level 4 §4.1: !important is invalid in @font-face descriptors and ignored.
          let validDecls := decls.filterMap fun d =>
            if d.important then none
            else some ({ prop := d.prop, value := d.value, important := false } : NativeDecl)
          if !validDecls.isEmpty then
            env := { env with fontFaces := env.fontFaces.push {
              media
              supports
              descriptors := validDecls
              origin := atPos
            } }
      else if name == "counter-style" then
        let decls := declsOpt.getD #[]
        if !containers.isEmpty || !extContainers.isEmpty || !scopes.isEmpty then
          env := { env with skipped := env.skipped.push {
            atPos, what := s!"@counter-style {prel}",
            reason := "invalid @counter-style container/scope nesting (kept for web)"
          } }
        else
          let trimmed := prel.trimAscii.toString
          let chars := trimmed.toList.toArray
          let validIdent : Bool := Id.run do
            if chars.isEmpty then return false
            let c0 := chars[0]!
            let isStart (c : Char) := c.isAlpha || c == '_' || c.toNat >= 0x80
            let isBody (c : Char) := c.isAlpha || c.isDigit || c == '_' || c == '-' || c.toNat >= 0x80
            if c0 == '-' then
              if chars.size < 2 then return false
              let c1 := chars[1]!
              if !(isStart c1 || c1 == '-') then return false
            else if !isStart c0 then
              return false
            for ci in [1:chars.size] do
              if !isBody chars[ci]! then return false
            return true
          let low := trimmed.toLower
          let forbidden :=
            low == "none" || low == "initial" || low == "inherit" || low == "unset" ||
            low == "revert" || low == "revert-layer" || low == "default" ||
            low == "decimal" || low == "disc" || low == "circle" || low == "square" ||
            low == "disclosure-open" || low == "disclosure-closed"
          let predefinedCi :=
            low == "decimal-leading-zero" || low == "lower-roman" || low == "upper-roman" ||
            low == "lower-alpha" || low == "lower-latin" || low == "upper-alpha" || low == "upper-latin" ||
            low == "lower-greek" || low == "armenian" || low == "lower-armenian" || low == "upper-armenian" ||
            low == "georgian" || low == "cjk-decimal" || low == "arabic-indic" ||
            low == "hiragana" || low == "katakana" || low == "hiragana-iroha" || low == "katakana-iroha" ||
            low == "hebrew" || low == "persian" || low == "thai" || low == "devanagari" ||
            low == "bengali" || low == "gujarati" || low == "gurmukhi" || low == "kannada" ||
            low == "malayalam" || low == "oriya" || low == "tamil" || low == "telugu" ||
            low == "lao" || low == "khmer" || low == "cambodian" || low == "myanmar" ||
            low == "tibetan" || low == "mongolian" ||
            low == "simp-chinese-informal" || low == "simp-chinese-formal" ||
            low == "trad-chinese-informal" || low == "trad-chinese-formal" ||
            low == "japanese-informal" || low == "japanese-formal" ||
            low == "korean-hangul-formal" || low == "korean-hanja-informal" || low == "korean-hanja-formal"
          if validIdent && !forbidden then
            -- CSS Counter Styles Level 3 §3: !important is invalid in @counter-style descriptors and ignored.
            let validDecls := decls.filterMap fun d =>
              if d.important then none
              else some ({ prop := d.prop, value := d.value, important := false } : NativeDecl)
            let canonicalName := if predefinedCi then low else trimmed
            env := { env with pendingCounterStyles := env.pendingCounterStyles.push {
              name := canonicalName
              layer
              media
              supports
              descriptors := validDecls
              origin := atPos
              sourceOrder := env.pendingCounterStyles.size
            } }
      else if name == "position-try" then
        if !containers.isEmpty || !extContainers.isEmpty || !scopes.isEmpty then
          env := { env with skipped := env.skipped.push {
            atPos, what := s!"@position-try {prel}",
            reason := "invalid @position-try container/scope nesting (kept for web)"
          } }
        else if let some decls := declsOpt then
          let trimmed := prel.trimAscii.toString
          let chars := trimmed.toList.toArray
          let isBody (ch : Char) : Bool :=
            ch.isAlphanum || ch == '-' || ch == '_' || ch.toNat >= 0x80
          -- CSS Anchor Positioning Level 1 §5: <dashed-ident> starts with `--` followed by >= 1 ident char.
          let validDashed : Bool := Id.run do
            if chars.size < 3 || chars[0]! != '-' || chars[1]! != '-' then return false
            for ci in [2:chars.size] do
              if !isBody chars[ci]! then return false
            return true
          if validDashed then
            -- CSS Anchor Positioning Level 1 §5.1 accepted @position-try properties (no !important, no custom props).
            let isAcceptedPosTryProp (p : String) : Bool :=
              match p with
              | "top" | "right" | "bottom" | "left"
              | "inset" | "inset-block" | "inset-block-start" | "inset-block-end"
              | "inset-inline" | "inset-inline-start" | "inset-inline-end"
              | "margin" | "margin-top" | "margin-right" | "margin-bottom" | "margin-left"
              | "margin-block" | "margin-block-start" | "margin-block-end"
              | "margin-inline" | "margin-inline-start" | "margin-inline-end"
              | "width" | "height" | "min-width" | "min-height" | "max-width" | "max-height"
              | "inline-size" | "block-size" | "min-inline-size" | "min-block-size"
              | "max-inline-size" | "max-block-size"
              | "align-self" | "justify-self" | "place-self"
              | "position-anchor" | "position-area" => true
              | _ => false
            let validDecls := decls.filterMap fun d =>
              let lp := d.prop.toLower
              if d.important || !isAcceptedPosTryProp lp then none
              else some ({ prop := lp, value := d.value, important := false } : NativeDecl)
            env := { env with pendingPositionTries := env.pendingPositionTries.push {
              name := trimmed
              layer
              media
              supports
              descriptors := validDecls
              origin := atPos
              sourceOrder := env.pendingPositionTries.size
            } }
      else if name == "font-palette-values" then
        if !containers.isEmpty || !extContainers.isEmpty || !scopes.isEmpty then
          env := { env with skipped := env.skipped.push {
            atPos, what := s!"@font-palette-values {prel}",
            reason := "invalid @font-palette-values container/scope nesting (kept for web)"
          } }
        else if let some decls := declsOpt then
          let trimmed := prel.trimAscii.toString
          let chars := trimmed.toList.toArray
          let isBody (ch : Char) : Bool :=
            ch.isAlphanum || ch == '-' || ch == '_' || ch.toNat >= 0x80
          -- CSS Fonts Level 4 §9.2: <dashed-ident> starts with `--` followed by >= 1 ident char.
          let validDashed : Bool := Id.run do
            if chars.size < 3 || chars[0]! != '-' || chars[1]! != '-' then return false
            for ci in [2:chars.size] do
              if !isBody chars[ci]! then return false
            return true
          if validDashed then
            let isAcceptedPaletteDesc (p : String) : Bool :=
              p == "font-family" || p == "base-palette" || p == "override-colors"
            let validDecls := decls.filterMap fun d =>
              let lp := d.prop.toLower
              if d.important || !isAcceptedPaletteDesc lp then none
              else some ({ prop := lp, value := d.value, important := false } : NativeDecl)
            env := { env with pendingFontPaletteValues := env.pendingFontPaletteValues.push {
              name := trimmed
              layer
              media
              supports
              descriptors := validDecls
              origin := atPos
              sourceOrder := env.pendingFontPaletteValues.size
            } }
      else if name == "view-transition" then
        if !containers.isEmpty || !extContainers.isEmpty || !scopes.isEmpty then
          env := { env with skipped := env.skipped.push {
            atPos, what := if prel.isEmpty then "@view-transition" else s!"@view-transition {prel}",
            reason := "invalid @view-transition container/scope nesting (kept for web)"
          } }
        else if !prel.trimAscii.toString.isEmpty then
          env := { env with skipped := env.skipped.push {
            atPos, what := s!"@view-transition {prel}",
            reason := "invalid non-empty @view-transition prelude (ignored per CSS View Transitions 2)"
          } }
        else if let some decls := declsOpt then
          let isAcceptedVtDesc (p : String) : Bool :=
            p == "navigation" || p == "types"
          let validDecls := decls.filterMap fun d =>
            let lp := d.prop.toLower
            if d.important || !isAcceptedVtDesc lp then none
            else some ({ prop := lp, value := d.value, important := false } : NativeDecl)
          env := { env with pendingViewTransitionRules := env.pendingViewTransitionRules.push {
            layer
            media
            supports
            descriptors := validDecls
            origin := atPos
            sourceOrder := env.pendingViewTransitionRules.size
          } }
      else if name == "import" || name == "charset" || name == "page" ||
              name == "property" || name == "namespace" || name == "theme" then
        let decls := declsOpt.getD #[]
        if name == "theme" && !decls.isEmpty && unconditional then
          for d in decls do
            env := { env with theme := recordThemeDecl env.theme d.prop d.value }
          let (env', themeLayer) := match layer with
            | some lp => (env, lp)
            | none => declareLayerInEnv env #[] "theme"
          env := { env' with pending := env'.pending.push {
            layer := some themeLayer, media, selector := ":root", decls,
            line := l, col := c, sheetPath := sh.path
          } }
        else
          env := { env with skipped := env.skipped.push {
            atPos, what := s!"@{name}", reason := "web-only at-rule"
          } }
      else
        env := { env with skipped := env.skipped.push {
          atPos, what := s!"@{name}", reason := "unknown at-rule (kept for web)"
        } }
  return env

private partial def standardAttributeNames (chain : Array ChainCompound) : Array String := Id.run do
  let mut names := #[]
  for c in chain do
    for a in c.attrs do
      if a.namespaceId == 1 && !names.contains a.name then names := names.push a.name
    for p in c.predicates do
      for branch in p.branches do
        for name in standardAttributeNames branch.chain do
          if !names.contains name then names := names.push name
  return names

/-- Flatten sheets into native rules (source order, Cascade 5 post-order `@layer`), `@keyframes`,
    `@font-face`, `@theme` / `:root` tokens, skip diagnostics, and post-order layer names. -/
def flattenAll (sheets : Array Sheet) : FlattenResult := Id.run do
  let mut env : WalkEnv := {}
  let baseMedia : MediaCond := {}
  for sh in sheets do
    env := walkSheetNodes sh.nodes sh none baseMedia #[] #[] #[] #[] false env
  let orderedPaths := postOrderLayers env.layerRoots #[] #[]
  let mut orderMap : Std.HashMap String UInt16 := {}
  let mut layerNames : Array String := Array.mkEmpty orderedPaths.size
  for i in [0:orderedPaths.size] do
    let p := orderedPaths[i]!
    let dotted := ".".intercalate p.toList
    layerNames := layerNames.push dotted
    orderMap := orderMap.insert dotted (UInt16.ofNat i)
  let mut rules : Array NativeRule := #[]
  let mut skipped := env.skipped
  for pr in env.pending do
    if pr.decls.isEmpty then
      continue
    let atPos := s!"{pr.sheetPath}:{pr.line}:{pr.col}"
    let nDecls := pr.decls.map fun d =>
      ({ prop := d.prop, value := d.value, important := d.important } : NativeDecl)
    for sel in splitTop pr.selector ',' do
      let effSel := if pr.scopes.isEmpty then sel else scopeRewriteSingleSelector sel
      match nativeChainsResult effSel with
      | .error why =>
        skipped := skipped.push { atPos, what := sel, reason := why }
      | .ok chains =>
        let (sa, sb, sc) := specificity effSel
        let spec := packSpecificity sa sb sc
        let lo : UInt16 := match pr.layer with
          | none => unlayered
          | some lp =>
            let dotted := ".".intercalate lp.toList
            orderMap[dotted]?.getD unlayered
        for chain in chains do
          let mut attrNames := standardAttributeNames chain
          for s in pr.scopes do
            for ch in s.rootBranches do
              for name in standardAttributeNames ch do
                if !attrNames.contains name then attrNames := attrNames.push name
            for ch in s.limitBranches do
              for name in standardAttributeNames ch do
                if !attrNames.contains name then attrNames := attrNames.push name
          for name in attrNames do
            skipped := skipped.push {
              atPos := atPos
              what := sel
              reason := s!"standard attribute [{name}] retained; host query context required, unavailable context remains unknown" }
          rules := rules.push {
            layerPath := pr.layer.getD #[]
            layerOrder := lo
            sourceOrder := UInt32.ofNat rules.size
            specificity := spec
            media := pr.media
            supports := pr.supports
            containers := pr.containers
            extContainers := pr.extContainers
            scopes := pr.scopes
            isStartingStyle := pr.isStartingStyle
            chain := chain
            decls := nDecls
            origin := atPos
          }
  let sortedCounterStyles := (env.pendingCounterStyles.map fun pc =>
    let lo : UInt16 := match pc.layer with
      | none => unlayered
      | some lp =>
        let dotted := ".".intercalate lp.toList
        orderMap[dotted]?.getD unlayered
    (lo, pc)).qsort fun a b =>
      if a.1 != b.1 then a.1 < b.1 else a.2.sourceOrder < b.2.sourceOrder
  let counterStyles : Array NativeCounterStyle := sortedCounterStyles.map fun (_, pc) => {
    name := pc.name
    media := pc.media
    supports := pc.supports
    descriptors := pc.descriptors
    origin := pc.origin
  }
  let sortedPositionTries := (env.pendingPositionTries.map fun pt =>
    let lo : UInt16 := match pt.layer with
      | none => unlayered
      | some lp =>
        let dotted := ".".intercalate lp.toList
        orderMap[dotted]?.getD unlayered
    (lo, pt)).qsort fun a b =>
      if a.1 != b.1 then a.1 < b.1 else a.2.sourceOrder < b.2.sourceOrder
  let positionTries : Array NativePositionTry := sortedPositionTries.map fun (_, pt) => {
    name := pt.name
    media := pt.media
    supports := pt.supports
    descriptors := pt.descriptors
    origin := pt.origin
  }
  let sortedFontFeatureValues := (env.pendingFontFeatureValues.map fun ffv =>
    let lo : UInt16 := match ffv.layer with
      | none => unlayered
      | some lp =>
        let dotted := ".".intercalate lp.toList
        orderMap[dotted]?.getD unlayered
    (lo, ffv)).qsort fun a b =>
      if a.1 != b.1 then a.1 < b.1 else a.2.sourceOrder < b.2.sourceOrder
  let fontFeatureValues : Array NativeFontFeatureValues := sortedFontFeatureValues.map fun (_, ffv) => {
    families := ffv.families
    media := ffv.media
    supports := ffv.supports
    entries := ffv.entries
    origin := ffv.origin
  }
  let sortedFontPaletteValues := (env.pendingFontPaletteValues.map fun fpv =>
    let lo : UInt16 := match fpv.layer with
      | none => unlayered
      | some lp =>
        let dotted := ".".intercalate lp.toList
        orderMap[dotted]?.getD unlayered
    (lo, fpv)).qsort fun a b =>
      if a.1 != b.1 then a.1 < b.1 else a.2.sourceOrder < b.2.sourceOrder
  let fontPaletteValues : Array NativeFontPaletteValues := sortedFontPaletteValues.map fun (_, fpv) => {
    name := fpv.name
    media := fpv.media
    supports := fpv.supports
    descriptors := fpv.descriptors
    origin := fpv.origin
  }
  let sortedViewTransitionRules := (env.pendingViewTransitionRules.map fun vt =>
    let lo : UInt16 := match vt.layer with
      | none => unlayered
      | some lp =>
        let dotted := ".".intercalate lp.toList
        orderMap[dotted]?.getD unlayered
    (lo, vt)).qsort fun a b =>
      if a.1 != b.1 then a.1 < b.1 else a.2.sourceOrder < b.2.sourceOrder
  let viewTransitionRules : Array NativeViewTransitionRule := sortedViewTransitionRules.map fun (_, vt) => {
    media := vt.media
    supports := vt.supports
    descriptors := vt.descriptors
    origin := vt.origin
  }
  return {
    rules
    keyframes := env.keyframes
    registrations := env.registrations
    fontFaces := env.fontFaces
    counterStyles
    positionTries
    fontFeatureValues
    fontPaletteValues
    viewTransitionRules
    theme := env.theme
    skipped
    layers := layerNames
  }

/-! ## Canonical Web `bundle.css` Serializer -/

partial def serializeNodes (nodes : Array CssNode) (indent : String := "") : String := Id.run do
  let mut parts : Array String := Array.mkEmpty nodes.size
  for n in nodes do
    match n with
    | .style sel decls _ _ =>
      let mut body := ""
      for d in decls do
        let impStr := if d.important then " !important" else ""
        body := body ++ s!"{indent}  {d.prop}: {d.value}{impStr};\n"
      parts := parts.push s!"{indent}{sel} \{\n{body}{indent}}\n"
    | .atRule name prel kidsOpt declsOpt rawOpt _ _ =>
      let head := if prel.isEmpty then s!"@{name}" else s!"@{name} {prel}"
      match kidsOpt, declsOpt, rawOpt with
      | some kids, _, _ =>
        let inner := serializeNodes kids (indent ++ "  ")
        parts := parts.push s!"{indent}{head} \{\n{inner}{indent}}\n"
      | none, some decls, _ =>
        if name == "theme" then
          let mut body := ""
          for d in decls do
            body := body ++ s!"{indent}    {d.prop}: {d.value};\n"
          parts := parts.push s!"{indent}@layer theme \{\n{indent}  :root \{\n{body}{indent}  }\n{indent}}\n"
        else
          let mut body := ""
          for d in decls do
            let impStr := if d.important then " !important" else ""
            body := body ++ s!"{indent}  {d.prop}: {d.value}{impStr};\n"
          parts := parts.push s!"{indent}{head} \{\n{body}{indent}}\n"
      | none, none, some raw =>
        parts := parts.push s!"{indent}{head} {raw}\n"
      | none, none, none =>
        parts := parts.push s!"{indent}{head};\n"
  return "".intercalate parts.toList

/-- Emit canonical web `bundle.css` across all sheets in cascade order. -/
def bundleCss (sheets : Array Sheet) (banner : String := "") : String := Id.run do
  let effectiveBanner :=
    if !banner.isEmpty then banner
    else
      match sheets.findSome? (fun s => if s.kind == "global" && !s.packageName.isEmpty then some s.packageName else none) with
      | some pkg => s!"bundle.css for {pkg}, generated by lakeport (lp_css) — do not edit"
      | none => "bundle.css, generated by lakeport (lp_css) — do not edit"
  let mut parts : Array String := #[s!"/* {effectiveBanner} */\n"]
  for sh in sheets do
    let label := if sh.canonical.isEmpty then sh.path else sh.canonical
    parts := parts.push s!"\n/* ---- {label} ({sh.kind}) ---- */\n"
    parts := parts.push (serializeNodes sh.nodes)
  return "".intercalate parts.toList

end LakeportCli.CssParser
