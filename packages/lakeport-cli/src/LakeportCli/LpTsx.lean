import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain

namespace LakeportCli.LpTsx

/-! ## Tag & Attribute Tables (Doc 135 §1.2–1.3, Doc 136 §1.1) -/

def containerTags : Array String := #[
  "div", "span", "header", "section", "main", "aside", "footer", "nav",
  "h1", "h2", "h3", "p",
  "article", "ul", "ol", "li", "table", "thead", "tbody", "tfoot",
  "tr", "th", "td", "h4", "h5", "h6", "code", "pre", "fieldset", "legend"
]

def tags : Array String := containerTags ++ #[
  "button", "input", "textarea", "a", "select", "option", "optgroup",
  "label", "form", "dialog", "hr"
]

def tagLean (t : String) : String :=
  if t == "section" then "ViewApi.ContainerTag.«section»"
  else "ViewApi.ContainerTag." ++ t

def elementEventAttrs : Array (String × String) := #[
  ("onClick", "click"), ("onPointerDown", "pointerDown"), ("onPointerMove", "pointerMove"),
  ("onPointerUp", "pointerUp"), ("onPointerCancel", "pointerCancel"),
  ("onKeyDown", "keyDown"), ("onKeyUp", "keyUp"), ("onFocus", "focus"), ("onBlur", "blur"),
  ("onScroll", "scroll"), ("onTouchStart", "touchStart"), ("onTouchMove", "touchMove"),
  ("onTouchEnd", "touchEnd"), ("onTouchCancel", "touchCancel"),
  ("onPan", "pan"), ("onPinch", "pinch"), ("onSwipe", "swipe"),
  ("onChange", "change"), ("onSubmit", "submit"), ("onClose", "close")
]

def a11yAttrs : Array String := #[
  "id", "role", "tabIndex", "focusCommand",
  "aria-label", "ariaLabel",
  "aria-labelledby", "ariaLabelledBy",
  "aria-describedby", "ariaDescribedBy",
  "aria-expanded", "ariaExpanded",
  "aria-selected", "ariaSelected",
  "aria-checked", "ariaChecked",
  "aria-pressed", "ariaPressed",
  "aria-disabled", "ariaDisabled",
  "aria-hidden", "ariaHidden",
  "aria-live", "ariaLive",
  "aria-modal", "ariaModal",
  "aria-controls", "ariaControls",
  "aria-current", "ariaCurrent"
]

def commonAttrs : Array String := #["class", "className", "key", "draggable", "dropZone",
  "label", "disabled", "enabled", "router", "flip", "flipId"] ++ a11yAttrs ++ elementEventAttrs.map (·.1)
def buttonAttrs : Array String := #[]
def inputAttrs : Array String := #[
  "value", "field", "error", "placeholder", "multiline",
  "type", "checked", "indeterminate", "min", "max", "step",
  "required", "readOnly", "autoComplete", "name", "form"
]
def linkAttrs : Array String := #["href", "target", "rel"]
def selectAttrs : Array String := #["value", "name", "multiple", "required", "form", "error"]
def optionAttrs : Array String := #["value", "selected", "disabled"]
def optgroupAttrs : Array String := #["label", "disabled"]
def labelAttrs : Array String := #["htmlFor", "for"]
def formAttrs : Array String := #["noValidate", "valid"]
def dialogAttrs : Array String := #["open", "isOpen", "modal"]
def keywordExprPrev : Array String := #[
  "then", "else", "do", "return", "in", "with", "fun", "pure", "some", "by", "from"
]

/-! ## Naming, Escaping, and JSX Text Normalization Helpers -/

/-- Convert `kebab-case` / `snake_case` CSS class names into `camelCase` (`card-title` -> `cardTitle`). -/
def camel (name : String) : String := Id.run do
  let mut parts : Array String := #[]
  let mut cur : Array Char := #[]
  for c in name.toList do
    if c == '-' || c == '_' then
      parts := parts.push (String.ofList cur.toList)
      cur := #[]
    else
      cur := cur.push c
  parts := parts.push (String.ofList cur.toList)
  if parts.isEmpty then return ""
  let mut out := parts[0]!
  for i in [1:parts.size] do
    let p := parts[i]!
    match p.toList with
    | [] => pure ()
    | c0 :: rest =>
      out := out ++ String.ofList (c0.toUpper :: rest)
  return out

private def hexByte2 (n : Nat) : String :=
  let hexDigit (d : Nat) : Char :=
    if d < 10 then Char.ofNat ('0'.toNat + d) else Char.ofNat ('a'.toNat + (d - 10))
  String.ofList [hexDigit ((n / 16) % 16), hexDigit (n % 16)]

/-- Render a Lean string literal `"..."` matching `lp_tsx.py` `lean_string`. -/
def leanString (s : String) : String := Id.run do
  let mut out : Array Char := #['"']
  for ch in s.toList do
    if ch == '\\' then
      out := out ++ #['\\', '\\']
    else if ch == '"' then
      out := out ++ #['\\', '"']
    else if ch == '\n' then
      out := out ++ #['\\', 'n']
    else if ch == '\t' then
      out := out ++ #['\\', 't']
    else if ch.toNat < 0x20 then
      out := out ++ ('\\' :: 'x' :: (hexByte2 ch.toNat).toList).toArray
    else
      out := out.push ch
  out := out.push '"'
  return String.ofList out.toList

def guillemet (name : String) : Except String String :=
  if name.any (fun c => c == '»' || c == '\n') then
    .error s!"class name '{name}' cannot be a Lean identifier"
  else
    .ok s!"«{name}»"

private def parseHexNat? (cs : List Char) : Option Nat := Id.run do
  if cs.isEmpty then return none
  let mut acc : Nat := 0
  for c in cs do
    if '0' <= c && c <= '9' then
      acc := acc * 16 + (c.toNat - '0'.toNat)
    else if 'a' <= c && c <= 'f' then
      acc := acc * 16 + 10 + (c.toNat - 'a'.toNat)
    else if 'A' <= c && c <= 'F' then
      acc := acc * 16 + 10 + (c.toNat - 'A'.toNat)
    else
      return none
  return some acc

/-- Unescape HTML character references (`&amp;`, `&lt;`, `&gt;`, `&quot;`, `&#39;`, `&#x...;`, etc.). -/
def htmlUnescape (s : String) : String := Id.run do
  let chars := s.toList.toArray
  let n := chars.size
  let mut i : Nat := 0
  let mut out : Array Char := #[]
  while i < n do
    if chars[i]! == '&' then
      let mut semi : Option Nat := none
      let mut k := i + 1
      while k < n && k <= i + 12 do
        if chars[k]! == ';' then
          semi := some k
          break
        if chars[k]! == '&' || chars[k]! == ' ' || chars[k]! == '\n' then
          break
        k := k + 1
      match semi with
      | none =>
        out := out.push '&'
        i := i + 1
      | some endSemi =>
        let body := (chars.extract (i + 1) endSemi).toList
        let decoded? : Option Char :=
          match body with
          | '#' :: 'x' :: hexCs | '#' :: 'X' :: hexCs =>
            match parseHexNat? hexCs with
            | some code => if code <= 0x10FFFF then some (Char.ofNat code) else none
            | none => none
          | '#' :: decCs =>
            match (String.ofList decCs).toNat? with
            | some code => if code <= 0x10FFFF then some (Char.ofNat code) else none
            | none => none
          | _ =>
            let ent := String.ofList body
            if ent == "amp" then some '&'
            else if ent == "lt" then some '<'
            else if ent == "gt" then some '>'
            else if ent == "quot" then some '"'
            else if ent == "apos" then some '\''
            else if ent == "nbsp" then some (Char.ofNat 0x00A0)
            else if ent == "middot" then some '·'
            else if ent == "mdash" then some '—'
            else if ent == "ndash" then some '–'
            else if ent == "hellip" then some '…'
            else if ent == "larr" then some '←'
            else if ent == "rarr" then some '→'
            else if ent == "uarr" then some '↑'
            else if ent == "darr" then some '↓'
            else if ent == "times" then some '×'
            else if ent == "copy" then some '©'
            else if ent == "bull" then some '•'
            else if ent == "check" then some '✓'
            else none
        match decoded? with
        | some ch =>
          out := out.push ch
          i := endSemi + 1
        | none =>
          out := out.push '&'
          i := i + 1
    else
      out := out.push chars[i]!
      i := i + 1
  return String.ofList out.toList

private def splitJsxLines (raw : String) : Array String := Id.run do
  let chars := raw.toList.toArray
  let n := chars.size
  let mut lines : Array String := #[]
  let mut cur : Array Char := #[]
  let mut i : Nat := 0
  while i < n do
    let c := chars[i]!
    if c == '\r' then
      lines := lines.push (String.ofList cur.toList)
      cur := #[]
      if i + 1 < n && chars[i + 1]! == '\n' then
        i := i + 2
      else
        i := i + 1
    else if c == '\n' then
      lines := lines.push (String.ofList cur.toList)
      cur := #[]
      i := i + 1
    else
      cur := cur.push c
      i := i + 1
  lines := lines.push (String.ofList cur.toList)
  return lines

/-- Babel `cleanJSXElementLiteralChild`: trim lines touching newlines, join with single space, HTML-unescape. -/
def jsxText (raw : String) : String := Id.run do
  let lines := splitJsxLines raw
  let mut lastNonEmpty : Nat := 0
  for i in [0:lines.size] do
    if lines[i]!.any (fun c => c != ' ' && c != '\t') then
      lastNonEmpty := i
  let mut out := ""
  for i in [0:lines.size] do
    let mut t := String.ofList (lines[i]!.toList.map fun c => if c == '\t' then ' ' else c)
    if i != 0 then
      t := strDropWhile t (· == ' ')
    if i + 1 != lines.size then
      t := strDropRightWhile t (· == ' ')
    if !t.isEmpty then
      if i != lastNonEmpty then
        t := t ++ " "
      out := out ++ t
  return if out.isEmpty then "" else htmlUnescape out

/-! ## Source Map Buffer (`Src` & `Out`) -/

private structure Src where
  text : String
  chars : Array Char
  starts : Array Nat
  deriving Inhabited

private def mkSrc (text : String) : Src := Id.run do
  let chars := text.toList.toArray
  let mut starts : Array Nat := #[0]
  for i in [0:chars.size] do
    if chars[i]! == '\n' then
      starts := starts.push (i + 1)
  return { text, chars, starts }

/-- Return `(line1, col0)` (1-based line, 0-based codepoint column) for codepoint offset `idx`. -/
private def Src.pos (s : Src) (idx : Nat) : Nat × Nat := Id.run do
  let mut lo : Nat := 0
  let mut hi : Nat := s.starts.size
  while lo + 1 < hi do
    let mid := (lo + hi) / 2
    if s.starts[mid]! <= idx then
      lo := mid
    else
      hi := mid
  return (lo + 1, idx - s.starts[lo]!)

private def Src.slice (s : Src) (i j : Nat) : String :=
  String.ofList (s.chars.extract i j).toList

private def Src.nlCount (s : Src) (a b : Nat) : Nat := Id.run do
  let stop := min b s.chars.size
  let mut cnt : Nat := 0
  for i in [a:stop] do
    if s.chars[i]! == '\n' then
      cnt := cnt + 1
  return cnt

private structure OutBuf where
  parts : Array String := #[]
  line : Nat := 1
  col : Nat := 0
  segments : Array Segment := #[]
  deriving Inhabited

private def OutBuf.adv (o : OutBuf) (text : String) : OutBuf := Id.run do
  let cs := text.toList
  let mut ln := o.line
  let mut cl := o.col
  for c in cs do
    if c == '\n' then
      ln := ln + 1
      cl := 0
    else
      cl := cl + 1
  return { o with line := ln, col := cl }

private def OutBuf.gen (o : OutBuf) (src : Src) (text : String) (atIdx : Nat) : OutBuf :=
  if text.isEmpty then o
  else
    let (sl, sc) := src.pos atIdx
    let seg : Segment := { genLine := o.line, genCol := o.col, srcLine := sl, srcCol := sc, verbatim := 0 }
    let o1 := { o with segments := o.segments.push seg, parts := o.parts.push text }
    o1.adv text

private def OutBuf.raw (o : OutBuf) (text : String) : OutBuf :=
  if text.isEmpty then o
  else ({ o with parts := o.parts.push text }).adv text

private def OutBuf.verbatim (o : OutBuf) (src : Src) (i j : Nat) : OutBuf := Id.run do
  let mut cur := o
  let mut k := i
  let stop := min j src.chars.size
  let mut runStart := i
  while k < stop do
    if src.chars[k]! == '\n' then
      if k > runStart then
        let piece := src.slice runStart k
        let (sl, sc) := src.pos runStart
        let seg : Segment := { genLine := cur.line, genCol := cur.col, srcLine := sl, srcCol := sc, verbatim := 1 }
        cur := ({ cur with segments := cur.segments.push seg, parts := cur.parts.push piece }).adv piece
      cur := cur.raw "\n"
      k := k + 1
      runStart := k
    else
      k := k + 1
  if stop > runStart then
    let piece := src.slice runStart stop
    let (sl, sc) := src.pos runStart
    let seg : Segment := { genLine := cur.line, genCol := cur.col, srcLine := sl, srcCol := sc, verbatim := 1 }
    cur := ({ cur with segments := cur.segments.push seg, parts := cur.parts.push piece }).adv piece
  return cur

private def OutBuf.render (o : OutBuf) : String :=
  "".intercalate o.parts.toList

private def OutBuf.appendSub (o : OutBuf) (sub : OutBuf) : OutBuf := Id.run do
  let baseLine := o.line
  let baseCol := o.col
  let mut segs := o.segments
  for s in sub.segments do
    let gl := baseLine + s.genLine - 1
    let gc := if s.genLine == 1 then baseCol + s.genCol else s.genCol
    segs := segs.push { s with genLine := gl, genCol := gc }
  let txt := sub.render
  let o1 := { o with segments := segs, parts := o.parts.push txt }
  return o1.adv txt

/-! ## Lean / TSX Lexer Character Predicates -/

private def isIdentStart (c : Char) : Bool :=
  let u := c.toNat
  ('A' <= c && c <= 'Z') || ('a' <= c && c <= 'z') || c == '_' ||
  (0x00C0 <= u && u <= 0x024F) ||
  (0x0370 <= u && u <= 0x03FF) ||
  (0x1F00 <= u && u <= 0x1FFF) ||
  (0x2100 <= u && u <= 0x214F)

private def isIdentCont (c : Char) : Bool :=
  let u := c.toNat
  isIdentStart c || ('0' <= c && c <= '9') || c == '\'' || c == '!' || c == '?' ||
  (0x2080 <= u && u <= 0x20CF)

private def isAsciiAlpha (c : Char) : Bool :=
  ('A' <= c && c <= 'Z') || ('a' <= c && c <= 'z')

private def isAsciiAlnum (c : Char) : Bool :=
  isAsciiAlpha c || ('0' <= c && c <= '9')

/-! ## TSX AST Nodes -/

private inductive AttrKind where
  | boolAttr
  | strAttr (val : String) (raw : String) (vat : Nat)
  | exprAttr (sub : OutBuf) (vat : Nat) (vend : Nat)
  deriving Inhabited

private structure TsxAttr where
  name : String
  atIdx : Nat
  kind : AttrKind
  deriving Inhabited

mutual
private inductive TsxChild where
  | empty (atIdx : Nat) (endIdx : Nat)
  | text (raw : String) (atIdx : Nat) (endIdx : Nat)
  | expr (sub : OutBuf) (atIdx : Nat) (endIdx : Nat)
  | elem (el : TsxElem) (atIdx : Nat) (endIdx : Nat)

private inductive TsxElem where
  | mk (tag : String) (attrs : Array TsxAttr) (children : Array TsxChild)
       (startIdx : Nat) (endIdx : Nat) (selfClosing : Bool)
end

private instance : Inhabited TsxChild := ⟨.empty 0 0⟩
private instance : Inhabited TsxElem := ⟨.mk "" #[] #[] 0 0 false⟩

@[inline] private def TsxElem.tag : TsxElem → String | .mk t _ _ _ _ _ => t
@[inline] private def TsxElem.attrs : TsxElem → Array TsxAttr | .mk _ a _ _ _ _ => a
@[inline] private def TsxElem.children : TsxElem → Array TsxChild | .mk _ _ c _ _ _ => c
@[inline] private def TsxElem.startIdx : TsxElem → Nat | .mk _ _ _ s _ _ => s
@[inline] private def TsxElem.endIdx : TsxElem → Nat | .mk _ _ _ _ e _ => e
@[inline] private def TsxElem.selfClosing : TsxElem → Bool | .mk _ _ _ _ _ sc => sc

/-! ## Compiler State & Core Lowering Pass -/

private structure CompState where
  nodeStyles : Array (String × OutBuf) := #[]
  diags : Array Diag := #[]
  bindings : Array CssBinding := #[]
  globalsUsed : Array (String × Nat × Nat) := #[]
  globalTokens : Array String := #[]
  imports : Array (String × Nat × Nat) := #[]
  deriving Inhabited

private structure CompCfg where
  src : Src
  path : String
  moduleName : String
  globalCheck : String → Bool
  precheck : Bool
  /-- `true` only while emitting the direct children of an `<svg>` element. -/
  inSvg : Bool := false

private def addErr (cfg : CompCfg) (st : CompState) (atIdx : Nat) (msg : String) (code : String := "lp") :
    CompState :=
  let (l, c0) := cfg.src.pos atIdx
  { st with diags := st.diags.push { file := cfg.path, line := l, col := c0 + 1, message := msg, code := code } }

private def startsWithAt (chars : Array Char) (idx : Nat) (pat : String) : Bool := Id.run do
  let pcs := pat.toList.toArray
  if idx + pcs.size > chars.size then return false
  for k in [0:pcs.size] do
    if chars[idx + k]! != pcs[k]! then return false
  return true

private def findSubstrFrom (chars : Array Char) (start : Nat) (pat : String) : Option Nat := Id.run do
  let pcs := pat.toList.toArray
  if pcs.isEmpty then return some start
  if start + pcs.size > chars.size then return none
  let limit := chars.size - pcs.size
  for idx in [start : limit + 1] do
    let mut ok := true
    for k in [0:pcs.size] do
      if chars[idx + k]! != pcs[k]! then
        ok := false
        break
    if ok then return some idx
  return none

private partial def identEnd (chars : Array Char) (i : Nat) : Nat := Id.run do
  let n := chars.size
  let mut j := i
  while true do
    if j < n && chars[j]! == '«' then
      match findSubstrFrom chars (j + 1) "»" with
      | none => return j
      | some k => j := k + 1
    else if j < n && isIdentStart chars[j]! then
      j := j + 1
      while j < n && isIdentCont chars[j]! do
        j := j + 1
    else
      return j
    if j + 1 < n && chars[j]! == '.' && (isIdentStart chars[j + 1]! || chars[j + 1]! == '«') then
      j := j + 1
    else
      return j
  return j

private def skipString (chars : Array Char) (i : Nat) : Except String Nat := do
  let n := chars.size
  let mut j := i + 1
  while j < n do
    if chars[j]! == '\\' then
      j := j + 2
    else if chars[j]! == '"' then
      return j + 1
    else
      j := j + 1
  .error "unterminated string"

private def skipInterp (chars : Array Char) (i : Nat) : Except String Nat := do
  -- `i` points at the `"` of `s!"..."`
  let n := chars.size
  let mut j := i + 1
  while j < n do
    let c := chars[j]!
    if c == '\\' then
      j := j + 2
    else if c == '"' then
      return j + 1
    else if c == '{' then
      let mut depth : Nat := 1
      j := j + 1
      while j < n && depth > 0 do
        if chars[j]! == '"' then
          j ← skipString chars j
        else if chars[j]! == '{' then
          depth := depth + 1; j := j + 1
        else if chars[j]! == '}' then
          depth := depth - 1; j := j + 1
        else
          j := j + 1
    else
      j := j + 1
  .error "unterminated interpolated string"

private def skipBlockComment (chars : Array Char) (i : Nat) : Except String Nat := do
  let n := chars.size
  let mut depth : Nat := 0
  let mut j := i
  while j < n do
    if startsWithAt chars j "/-" then
      depth := depth + 1
      j := j + 2
    else if startsWithAt chars j "-/" then
      depth := depth - 1
      j := j + 2
      if depth == 0 then
        return j
    else
      j := j + 1
  .error "unterminated block comment"

private def charLiteralEnd? (chars : Array Char) (i : Nat) : Option Nat := Id.run do
  let n := chars.size
  if i + 2 >= n || chars[i]! != '\'' then return none
  let c1 := chars[i + 1]!
  if c1 == '\'' || c1 == '\n' then return none
  if c1 != '\\' then
    if chars[i + 2]! == '\'' then return some (i + 3) else return none
  -- Escaped char literal `'\...'`
  if i + 3 >= n then return none
  let esc := chars[i + 2]!
  let isHex (ch : Char) : Bool :=
    ('0' <= ch && ch <= '9') || ('a' <= ch && ch <= 'f') || ('A' <= ch && ch <= 'F')
  if esc == 'x' then
    if i + 5 < n && isHex chars[i + 3]! && isHex chars[i + 4]! && chars[i + 5]! == '\'' then
      return some (i + 6)
    else
      return none
  if esc == 'u' then
    if i + 7 < n && isHex chars[i + 3]! && isHex chars[i + 4]! && isHex chars[i + 5]! &&
        isHex chars[i + 6]! && chars[i + 7]! == '\'' then
      return some (i + 8)
    else
      return none
  if chars[i + 3]! == '\'' then return some (i + 4) else return none

private def scanNumberEnd (chars : Array Char) (i : Nat) : Nat := Id.run do
  let n := chars.size
  if i + 2 <= n && chars[i]! == '0' then
    let c1 := chars[i + 1]!
    if c1 == 'x' || c1 == 'X' then
      let mut j := i + 2
      while j < n && (('0' <= chars[j]! && chars[j]! <= '9') ||
          ('a' <= chars[j]! && chars[j]! <= 'f') || ('A' <= chars[j]! && chars[j]! <= 'F') ||
          chars[j]! == '_') do
        j := j + 1
      if j > i + 2 then return j
    if c1 == 'b' || c1 == 'B' then
      let mut j := i + 2
      while j < n && (chars[j]! == '0' || chars[j]! == '1' || chars[j]! == '_') do
        j := j + 1
      if j > i + 2 then return j
    if c1 == 'o' || c1 == 'O' then
      let mut j := i + 2
      while j < n && (('0' <= chars[j]! && chars[j]! <= '7') || chars[j]! == '_') do
        j := j + 1
      if j > i + 2 then return j
  let mut j := i + 1
  while j < n && (('0' <= chars[j]! && chars[j]! <= '9') || chars[j]! == '_') do
    j := j + 1
  if j + 1 < n && chars[j]! == '.' && ('0' <= chars[j + 1]! && chars[j + 1]! <= '9') then
    j := j + 1
    while j < n && ('0' <= chars[j]! && chars[j]! <= '9') do
      j := j + 1
  if j < n && (chars[j]! == 'e' || chars[j]! == 'E') then
    let mut k := j + 1
    if k < n && (chars[k]! == '+' || chars[k]! == '-') then
      k := k + 1
    if k < n && ('0' <= chars[k]! && chars[k]! <= '9') then
      while k < n && ('0' <= chars[k]! && chars[k]! <= '9') do
        k := k + 1
      j := k
  return j

private def isTsxStart (chars : Array Char) (i : Nat) (prev : String) : Bool :=
  if i + 1 >= chars.size || chars[i]! != '<' then false
  else
    let nxt := chars[i + 1]!
    if !(isAsciiAlpha nxt || nxt == '>') then false
    else if nxt == '>' then
      !(prev == "ident" || prev == "num" || prev == "close" || prev == "str")
    else if prev == "ident" || prev == "num" || prev == "close" || prev == "str" then
      i > 0 && (chars[i - 1]! == ' ' || chars[i - 1]! == '\t' || chars[i - 1]! == '\n')
    else
      true

private def classTokens (value : String) (atIdx : Nat) : Array (String × Nat) := Id.run do
  let cs := value.toList.toArray
  let n := cs.size
  let mut i : Nat := 0
  let mut out : Array (String × Nat) := #[]
  while i < n do
    let c := cs[i]!
    if c == ' ' || c == '\t' || c == '\r' || c == '\n' then
      i := i + 1
    else
      let start := i
      while i < n && cs[i]! != ' ' && cs[i]! != '\t' && cs[i]! != '\r' && cs[i]! != '\n' do
        i := i + 1
      let tok := String.ofList (cs.extract start i).toList
      out := out.push (tok, atIdx + start)
  return out

private def globalRef (cfg : CompCfg) (st : CompState) (tok : String) (atIdx : Nat) :
    Except String (String × CompState) := do
  let ok := cfg.globalCheck tok
  let mut st1 := st
  if !ok && cfg.precheck then
    st1 := addErr cfg st1 atIdx
      s!"unknown CSS class \"{tok}\": not defined by the global stylesheet and not a supported utility"
      "css-global"
  if ok then
    if !st1.globalTokens.contains tok then
      st1 := { st1 with globalTokens := st1.globalTokens.push tok }
    let (l, c0) := cfg.src.pos atIdx
    st1 := { st1 with globalsUsed := st1.globalsUsed.push (tok, l, c0 + 1) }
  let g ← guillemet tok
  return ("AppCss." ++ g, st1)

private def emitClassList (cfg : CompCfg) (st : CompState) (out : OutBuf)
    (toks : Array (String × Nat)) (atIdx : Nat) : Except String (OutBuf × CompState) := do
  let mut curOut := out.gen cfg.src "LakeportStyle.cx [" atIdx
  let mut curSt := st
  for k in [0:toks.size] do
    let (tok, p) := toks[k]!
    if k > 0 then
      curOut := curOut.raw ", "
    let (refStr, stNext) ← globalRef cfg curSt tok p
    curSt := stNext
    curOut := curOut.gen cfg.src refStr p
  curOut := curOut.raw "]"
  return (curOut, curSt)

private def emitGlobalClasses (cfg : CompCfg) (st : CompState) (out : OutBuf) (i j : Nat) :
    Except String (OutBuf × CompState) := do
  let raw := cfg.src.slice (i + 1) (j - 1)
  let mut st1 := st
  if raw.any (fun c => c == '\\' || c == '{') then
    st1 := addErr cfg st1 i "class strings must be plain literals"
  let o1 := out.gen cfg.src "(" i
  let (o2, st2) ← emitClassList cfg st1 o1 (classTokens raw (i + 1)) i
  let o3 := o2.gen cfg.src ")" (j - 1)
  return (o3, st2)

private def checkBindingRef (cfg : CompCfg) (st : CompState) (atIdx : Nat) (word : String) : CompState :=
  if !cfg.precheck then st
  else
    let parts := word.splitOn "."
    if parts.length < 2 then st
    else
      let head := parts[0]!
      match st.bindings.find? (fun b => b.name == head) with
      | none => st
      | some b =>
        match b.sheet with
        | none => st
        | some sh =>
          let rawMember := parts[1]!
          let member :=
            if rawMember.startsWith "«" && rawMember.endsWith "»" && rawMember.length >= 2 then
              strTake (strDrop rawMember 1) (rawMember.length - 2)
            else
              rawMember
          if b.aliases.any (fun (a, _) => a == member) then
            st
          else
            let knownNames := (sh.exports.map (·.1)).qsort Toolchain.byteLt
            let knownStr := if knownNames.isEmpty then "(none)" else ", ".intercalate knownNames.toList
            addErr cfg st atIdx s!"unknown local CSS class {head}.{member}: {b.path} defines {knownStr}" "css-local"

private def skipWsChars (chars : Array Char) (i : Nat) : Nat := Id.run do
  let mut j := i
  while j < chars.size && (chars[j]! == ' ' || chars[j]! == '\t' || chars[j]! == '\r' || chars[j]! == '\n') do
    j := j + 1
  return j

private def parseTagName? (chars : Array Char) (i : Nat) : Option (String × Nat) := Id.run do
  let n := chars.size
  if i >= n || !isAsciiAlpha chars[i]! then return none
  let mut j := i + 1
  while j < n && (isAsciiAlnum chars[j]! || chars[j]! == '_') do
    j := j + 1
  while j + 1 < n && (chars[j]! == '.' || chars[j]! == '-') && isAsciiAlpha chars[j + 1]! do
    j := j + 2
    while j < n && (isAsciiAlnum chars[j]! || chars[j]! == '_') do
      j := j + 1
  return some (String.ofList (chars.extract i j).toList, j)

private def parseAttrName? (chars : Array Char) (i : Nat) : Option (String × Nat) := Id.run do
  let n := chars.size
  if i + 2 < n && chars[i]! == '-' && chars[i + 1]! == '-' then
    let c2 := chars[i + 2]!
    if isAsciiAlnum c2 || c2 == '_' || c2 == '-' then
      let mut j := i + 3
      while j < n && (isAsciiAlnum chars[j]! || chars[j]! == '_' || chars[j]! == '-') do
        j := j + 1
      return some (String.ofList (chars.extract i j).toList, j)
  if i < n && (isAsciiAlpha chars[i]! || chars[i]! == '_') then
    let mut j := i + 1
    while j < n do
      let ch := chars[j]!
      if isAsciiAlnum ch || ch == '_' || ch == ':' || ch == '.' || ch == '-' then
        j := j + 1
      else
        break
    return some (String.ofList (chars.extract i j).toList, j)
  return none

private def isOnlyCommentsAndWs (inner : String) : Bool := Id.run do
  let cs := inner.toList.toArray
  let n := cs.size
  let mut i : Nat := 0
  while i < n do
    let c := cs[i]!
    if c == ' ' || c == '\t' || c == '\r' || c == '\n' then
      i := i + 1
    else if startsWithAt cs i "--" then
      while i < n && cs[i]! != '\n' do
        i := i + 1
    else if startsWithAt cs i "/-" then
      let mut depth : Nat := 1
      i := i + 2
      while i < n && depth > 0 do
        if startsWithAt cs i "/-" then
          depth := depth + 1; i := i + 2
        else if startsWithAt cs i "-/" then
          depth := depth - 1; i := i + 2
        else
          i := i + 1
    else
      return false
  return true

private def isValidLeanIdentAscii (s : String) : Bool :=
  match s.toList with
  | [] => false
  | c0 :: rest =>
    (isAsciiAlpha c0 || c0 == '_') && rest.all (fun c => isAsciiAlnum c || c == '_')

private def attrValueEmit (cfg : CompCfg) (out : OutBuf) (a : TsxAttr) : OutBuf :=
  match a.kind with
  | .strAttr val _ vat =>
    out.gen cfg.src (leanString val) vat
  | .exprAttr sub vat vend =>
    let o1 := out.gen cfg.src "(" vat
    let o2 := o1.appendSub sub
    o2.gen cfg.src ")" vend
  | .boolAttr =>
    out.gen cfg.src "true" a.atIdx

private partial def childNewlines (src : Src) : TsxChild → Nat
  | .elem el _ _ => src.nlCount el.startIdx el.endIdx
  | .expr _ atIdx endIdx => src.nlCount (atIdx + 1) (endIdx - 1)
  | .empty _ _ => 0
  | .text _ _ _ => 0

private def unaccountedNewlines (src : Src) (el : TsxElem) : Nat := Id.run do
  let total := src.nlCount el.startIdx el.endIdx
  let mut produced : Nat := 0
  for a in el.attrs do
    if let .exprAttr _ vat vend := a.kind then
      produced := produced + src.nlCount vat vend
  for ch in el.children do
    produced := produced + childNewlines src ch
  return total - produced

private def emitAttrsStruct (cfg : CompCfg) (st : CompState) (out : OutBuf)
    (el : TsxElem) (allowed : Array String) : Except String (OutBuf × CompState) := do
  let tag := el.tag
  let mut curSt := st
  let cls := el.attrs.filter (fun a => a.name == "class" || a.name == "className")
  let data := el.attrs.filter (fun a => a.name.startsWith "data-")
  let vars := el.attrs.filter (fun a => a.name.startsWith "--")
  for a in el.attrs do
    let nm := a.name
    if nm == "data-submit" || nm == "data-hotkey" || nm == "data-flip-id" || nm == "data-lp-url" || nm == "data-lp-can-back" ||
        nm.startsWith "data-lp-svg" || nm.startsWith "data-lp-img" || nm.startsWith "data-lp-native" then
      curSt := addErr cfg curSt a.atIdx s!"{nm} is a retired semantic tunnel; use typed element properties" "tsx-attr"
      continue
    if commonAttrs.contains nm || nm.startsWith "data-" || nm.startsWith "--" || allowed.contains nm then
      continue
    curSt := addErr cfg curSt a.atIdx s!"unsupported attribute {nm} on <{tag}>"
      (if tags.contains tag || tag == "img" || tag == "native-view" then "tsx-attr" else "tsx-svg")

  let mut curOut := out.gen cfg.src "({ " el.startIdx
  let mut first := true
  if cls.size > 1 then
    curSt := addErr cfg curSt cls[1]!.atIdx "class given twice"
  if h : 0 < cls.size then
    let a := cls[0]
    if !first then curOut := curOut.raw ", "
    first := false
    curOut := curOut.gen cfg.src "className := " a.atIdx
    match a.kind with
    | .strAttr _ raw vat =>
      let (oNext, stNext) ← emitClassList cfg curSt curOut (classTokens raw vat) vat
      curOut := oNext; curSt := stNext
    | .exprAttr sub vat vend =>
      curOut := curOut.gen cfg.src "LakeportStyle.ToClassList.toClassList (" vat
      curOut := curOut.appendSub sub
      curOut := curOut.gen cfg.src ")" vend
    | .boolAttr =>
      curSt := addErr cfg curSt a.atIdx "class needs a value"
      curOut := curOut.raw "LakeportStyle.ClassList.empty"

  if h : 0 < data.size then
    if !first then curOut := curOut.raw ", "
    first := false
    curOut := curOut.gen cfg.src "dataAttrs := LakeportStyle.attrList [" data[0].atIdx
    for k in [0:data.size] do
      let a := data[k]!
      if k > 0 then curOut := curOut.raw ", "
      let keyName := strDrop a.name 5
      curOut := curOut.gen cfg.src s!"({leanString keyName}, LakeportStyle.ToAttr.toAttr " a.atIdx
      curOut := attrValueEmit cfg curOut a
      curOut := curOut.raw ")"
    curOut := curOut.raw "]"

  if h : 0 < vars.size then
    if !first then curOut := curOut.raw ", "
    first := false
    curOut := curOut.gen cfg.src "styleVars := LakeportStyle.attrList [" vars[0].atIdx
    for k in [0:vars.size] do
      let a := vars[k]!
      if k > 0 then curOut := curOut.raw ", "
      curOut := curOut.gen cfg.src s!"({leanString a.name}, LakeportStyle.ToAttr.toAttr " a.atIdx
      curOut := attrValueEmit cfg curOut a
      curOut := curOut.raw ")"
    curOut := curOut.raw "]"

  for nm in #["draggable", "dropZone"] do
    if let some a := el.attrs.find? (fun x => x.name == nm) then
      if !first then curOut := curOut.raw ", "
      first := false
      curOut := curOut.gen cfg.src s!"{nm} := " a.atIdx
      match a.kind with
      | .exprAttr _ _ _ => pure ()
      | _ => curSt := addErr cfg curSt a.atIdx (nm ++ " takes an Option Nat expression, e.g. " ++ nm ++ "={some task.id}")
      curOut := attrValueEmit cfg curOut a

  curOut := curOut.gen cfg.src " } : LakeportStyle.Attrs)" el.startIdx
  return (curOut, curSt)

/-! ### SVG lowering to typed semantic properties -/

def svgDefaultViewBox : String := "0 0 24 24"

def svgShapeTags : Array String := #[
  "path", "circle", "rect", "line", "polyline", "polygon", "ellipse", "stop"
]

def svgContainerTags : Array String := #[
  "g", "defs", "linearGradient", "radialGradient", "clipPath"
]

def svgChildTags : Array String := svgShapeTags ++ svgContainerTags

/-- `(TSX attribute, dataAttr key)` for `<svg>`; kebab-case and camelCase stroke spellings map to the same key. -/
def svgRootAttrMap : Array (String × String) := #[
  ("viewBox", "viewBox"), ("fill", "fill"), ("stroke", "stroke"),
  ("strokeWidth", "strokeWidth"), ("stroke-width", "strokeWidth"),
  ("strokeLinecap", "strokeLinecap"), ("stroke-linecap", "strokeLinecap"),
  ("strokeLinejoin", "strokeLinejoin"), ("stroke-linejoin", "strokeLinejoin"),
  ("width", "width"), ("height", "height"), ("opacity", "opacity")
]

private def svgPaintAttrMap : Array (String × String) := #[
  ("fill", "fill"), ("stroke", "stroke"),
  ("strokeWidth", "strokeWidth"), ("stroke-width", "strokeWidth"),
  ("strokeLinecap", "strokeLinecap"), ("stroke-linecap", "strokeLinecap"),
  ("strokeLinejoin", "strokeLinejoin"), ("stroke-linejoin", "strokeLinejoin"),
  ("opacity", "opacity"),
  ("fillOpacity", "fillOpacity"), ("fill-opacity", "fillOpacity"),
  ("strokeOpacity", "strokeOpacity"), ("stroke-opacity", "strokeOpacity"),
  ("fillRule", "fillRule"), ("fill-rule", "fillRule"),
  ("clipRule", "clipRule"), ("clip-rule", "clipRule"),
  ("clipPath", "clipPath"), ("clip-path", "clipPath"),
  ("transform", "transform"), ("id", "id")
]

/-- Per-shape `(TSX attribute, dataAttr key)` tables, in emission order. -/
def svgShapeAttrMap (tag : String) : Array (String × String) :=
  match tag with
  | "path" => #[("d", "d")] ++ svgPaintAttrMap
  | "circle" => #[("cx", "cx"), ("cy", "cy"), ("r", "r")] ++ svgPaintAttrMap
  | "ellipse" => #[("cx", "cx"), ("cy", "cy"), ("rx", "rx"), ("ry", "ry")] ++ svgPaintAttrMap
  | "rect" =>
    #[("x", "x"), ("y", "y"), ("width", "width"), ("height", "height"), ("rx", "rx"), ("ry", "ry")] ++ svgPaintAttrMap
  | "line" =>
    #[("x1", "lp-x1"), ("y1", "lp-y1"), ("x2", "lp-x2"), ("y2", "lp-y2")] ++ svgPaintAttrMap
  | "polyline" => #[("points", "points")] ++ svgPaintAttrMap
  | "polygon" => #[("points", "points")] ++ svgPaintAttrMap
  | "stop" =>
    #[("offset", "offset"),
      ("stopColor", "stopColor"), ("stop-color", "stopColor"),
      ("stopOpacity", "stopOpacity"), ("stop-opacity", "stopOpacity"),
      ("id", "id")]
  | "g" => svgPaintAttrMap
  | "defs" => #[("id", "id")]
  | "linearGradient" =>
    #[("id", "id"), ("x1", "lp-x1"), ("y1", "lp-y1"), ("x2", "lp-x2"), ("y2", "lp-y2"),
      ("gradientUnits", "gradientUnits"), ("gradientTransform", "transform")]
  | "radialGradient" =>
    #[("id", "id"), ("cx", "cx"), ("cy", "cy"), ("r", "r"), ("fx", "fx"), ("fy", "fy"),
      ("gradientUnits", "gradientUnits"), ("gradientTransform", "transform")]
  | "clipPath" => #[("id", "id"), ("clipPathUnits", "clipPathUnits"), ("transform", "transform")]
  | _ => #[]

/-- Attributes a shape must carry. -/
def svgShapeRequired (tag : String) : Array String :=
  match tag with
  | "path" => #["d"]
  | "circle" => #["r"]
  | "ellipse" => #["rx", "ry"]
  | "rect" => #["width", "height"]
  | "line" => #["x1", "y1", "x2", "y2"]
  | "polyline" => #["points"]
  | "polygon" => #["points"]
  | "stop" => #["offset"]
  | "linearGradient" | "radialGradient" | "clipPath" => #["id"]
  | _ => #[]

/-- Authored image attributes, lowered directly into typed image properties. -/
def imgAttrs : Array String :=
  #["src", "alt", "fit", "objectFit", "width", "height", "loading", "decoding"]

/-- Authored native-view attributes, lowered directly into typed native properties. -/
def nativeViewAttrs : Array String := #["view", "props"]

private def emitValueOr (cfg : CompCfg) (out : OutBuf) (el : TsxElem) (name fallback : String) : OutBuf :=
  match el.attrs.find? (fun a => a.name == name) with
  | some a => attrValueEmit cfg out a
  | none => out.raw fallback

/-- Presentation contains CSS and user data only; semantic properties are emitted separately. -/
private def emitElementStyle (cfg : CompCfg) (st : CompState) (out : OutBuf)
    (el : TsxElem) (allowed : Array String) : Except String (OutBuf × CompState) := do
  let (attrs, nextSt) ← emitAttrsStruct cfg st {} el allowed
  return ((out.raw "(").appendSub attrs |>.raw ")", nextSt)

private def parseIntLiteral? (s : String) : Option Int :=
  if s.startsWith "-" then
    ((strDrop s 1).toNat?).map fun n => - (Int.ofNat n)
  else
    s.toNat?.map Int.ofNat

private def findAttrPair (el : TsxElem) (kebab camel : String) (cfg : CompCfg) (st : CompState) :
    Option TsxAttr × CompState :=
  let a1 := el.attrs.find? (fun a => a.name == kebab)
  let a2 := el.attrs.find? (fun a => a.name == camel)
  match a1, a2 with
  | some _, some b => (a1, addErr cfg st b.atIdx s!"<{el.tag}> sets both {kebab} and {camel}" "tsx-attr")
  | some a, none => (some a, st)
  | none, some b => (some b, st)
  | none, none => (none, st)

private def emitOptStringVal (cfg : CompCfg) (st : CompState) (out : OutBuf) (a : TsxAttr) : OutBuf × CompState :=
  match a.kind with
  | .strAttr val _ vat => (out.gen cfg.src s!"some {leanString val}" vat, st)
  | .exprAttr sub vat vend =>
    let o1 := out.gen cfg.src "LakeportStyle.ToOptString.toOptString (" vat
    let o2 := o1.appendSub sub
    (o2.gen cfg.src ")" vend, st)
  | .boolAttr =>
    (out.raw "none", addErr cfg st a.atIdx s!"{a.name} requires a value" "tsx-attr")

private def emitOptBoolVal (cfg : CompCfg) (st : CompState) (out : OutBuf) (a : TsxAttr) : OutBuf × CompState :=
  match a.kind with
  | .boolAttr => (out.gen cfg.src "some true" a.atIdx, st)
  | .strAttr val _ vat =>
    if val == "true" then (out.gen cfg.src "some true" vat, st)
    else if val == "false" then (out.gen cfg.src "some false" vat, st)
    else (out.raw "none", addErr cfg st a.atIdx s!"unsupported boolean value {val} for {a.name} (expected \"true\", \"false\", or \{expr})" "tsx-attr")
  | .exprAttr sub vat vend =>
    let o1 := out.gen cfg.src "LakeportStyle.ToOptBool.toOptBool (" vat
    let o2 := o1.appendSub sub
    (o2.gen cfg.src ")" vend, st)

private def emitElementProps (cfg : CompCfg) (st : CompState) (out : OutBuf) (el : TsxElem) : OutBuf × CompState := Id.run do
  let mut o := out.gen cfg.src "({ content := " el.startIdx
  let mut st := st
  let tag := el.tag
  let isSvgEl := tag == "svg" || svgChildTags.contains tag
  if tag == "button" then o := o.raw ".button"
  else if tag == "input" || tag == "textarea" then
    o := o.raw "(.input { "
    let inputTypeStr : Option String :=
      match el.attrs.find? (fun a => a.name == "type") with
      | some { kind := .strAttr val _ _, .. } => some val
      | _ => none
    let isCheckOrFile := inputTypeStr == some "checkbox" || inputTypeStr == some "radio" || inputTypeStr == some "file" || el.attrs.any (fun a => a.name == "checked")
    if !el.attrs.any (fun a => a.name == "value") && !isCheckOrFile then
      st := addErr cfg st el.startIdx ("<" ++ tag ++ "> needs value={…}") "tsx-attr"
    o := o.raw "value := "
    o := emitValueOr cfg o el "value" "\"\""
    o := o.raw ", field := "
    if !el.attrs.any (fun a => a.name == "field") && !el.attrs.any (fun a => a.name == "onChange") then
      st := addErr cfg st el.startIdx ("<" ++ tag ++ "> needs field={…}") "tsx-attr"
    o := emitValueOr cfg o el "field" "default"
    o := o.raw ", error := "
    o := emitValueOr cfg o el "error" "none"
    o := o.raw ", placeholder := "
    o := emitValueOr cfg o el "placeholder" "\"\""
    o := o.raw ", mode := (if "
    o := emitValueOr cfg o el "multiline" (if tag == "textarea" then "true" else "false")
    o := o.raw " then .multiline else .singleLine)"
    if let some a := el.attrs.find? (fun a => a.name == "type") then
      o := o.raw ", inputType := "
      match a.kind with
      | .strAttr val _ vat =>
        let validTypes := #["text", "password", "email", "number", "search", "tel", "url", "date", "checkbox", "radio", "range", "file"]
        if !validTypes.contains val then
          st := addErr cfg st a.atIdx s!"unsupported input type \"{val}\"" "tsx-attr"
          o := o.raw ".text"
        else
          o := o.gen cfg.src ("." ++ val) vat
      | .exprAttr sub vat vend =>
        o := o.gen cfg.src "LakeportStyle.ToInputType.toInputType (" vat
        o := o.appendSub sub
        o := o.gen cfg.src ")" vend
      | .boolAttr =>
        st := addErr cfg st a.atIdx "type requires a value" "tsx-attr"
        o := o.raw ".text"
    for bname in #["checked", "indeterminate", "required", "readOnly"] do
      if let some a := el.attrs.find? (fun a => a.name == bname) then
        o := o.raw s!", {bname} := "
        o := attrValueEmit cfg o a
    for sname in #["min", "max", "step", "autoComplete", "name", "form"] do
      if let some a := el.attrs.find? (fun a => a.name == sname) then
        o := o.raw s!", {sname} := "
        let (o1, st1) := emitOptStringVal cfg st o a
        o := o1; st := st1
    o := o.raw " })"
  else if tag == "a" then
    if !el.attrs.any (fun a => a.name == "href") then
      st := addErr cfg st el.startIdx "<a> needs href=\"…\" or href={…}" "tsx-attr"
    o := o.raw "(.link { href := "
    o := emitValueOr cfg o el "href" "\"\""
    if let some a := el.attrs.find? (fun a => a.name == "target") then
      o := o.raw ", target := "
      match a.kind with
      | .strAttr val _ vat =>
        match val with
        | "_self" => o := o.gen cfg.src ".self" vat
        | "_blank" => o := o.gen cfg.src ".blank" vat
        | "_parent" => o := o.gen cfg.src ".parent" vat
        | "_top" => o := o.gen cfg.src ".top" vat
        | _ =>
          st := addErr cfg st a.atIdx s!"unsupported <a> target \"{val}\" (expected _self, _blank, _parent, _top)" "tsx-attr"
          o := o.raw ".self"
      | .exprAttr sub vat vend =>
        o := o.gen cfg.src "LakeportStyle.ToLinkTarget.toLinkTarget (" vat
        o := o.appendSub sub
        o := o.gen cfg.src ")" vend
      | .boolAttr =>
        st := addErr cfg st a.atIdx "target requires a value" "tsx-attr"
        o := o.raw ".self"
    if let some a := el.attrs.find? (fun a => a.name == "rel") then
      o := o.raw ", rel := "
      let (o1, st1) := emitOptStringVal cfg st o a
      o := o1; st := st1
    o := o.raw " })"
  else if tag == "select" then
    o := o.raw "(.select { value := "
    o := emitValueOr cfg o el "value" "\"\""
    for sname in #["name", "form", "error"] do
      if let some a := el.attrs.find? (fun a => a.name == sname) then
        o := o.raw s!", {sname} := "
        let (o1, st1) := emitOptStringVal cfg st o a
        o := o1; st := st1
    for bname in #["multiple", "required"] do
      if let some a := el.attrs.find? (fun a => a.name == bname) then
        o := o.raw s!", {bname} := "
        o := attrValueEmit cfg o a
    o := o.raw " })"
  else if tag == "option" then
    o := o.raw "(.option { value := "
    o := emitValueOr cfg o el "value" "\"\""
    for bname in #["selected", "disabled"] do
      if let some a := el.attrs.find? (fun a => a.name == bname) then
        o := o.raw s!", {bname} := "
        o := attrValueEmit cfg o a
    o := o.raw " })"
  else if tag == "optgroup" then
    o := o.raw "(.optgroup { label := "
    o := emitValueOr cfg o el "label" "\"\""
    if let some a := el.attrs.find? (fun a => a.name == "disabled") then
      o := o.raw ", disabled := "
      o := attrValueEmit cfg o a
    o := o.raw " })"
  else if tag == "label" then
    o := o.raw "(.label { "
    let (forAttr, st1) := findAttrPair el "for" "htmlFor" cfg st
    st := st1
    if let some a := forAttr then
      o := o.raw "htmlFor := "
      let (o1, st2) := emitOptStringVal cfg st o a
      o := o1; st := st2
    o := o.raw " })"
  else if tag == "form" then
    o := o.raw "(.form { "
    let mut nf := 0
    if let some a := el.attrs.find? (fun a => a.name == "noValidate") then
      nf := nf + 1
      o := o.raw "noValidate := "
      o := attrValueEmit cfg o a
    if let some a := el.attrs.find? (fun a => a.name == "valid") then
      if nf > 0 then o := o.raw ", "
      o := o.raw "valid := "
      let (o1, st1) := emitOptBoolVal cfg st o a
      o := o1; st := st1
    o := o.raw " })"
  else if tag == "dialog" then
    o := o.raw "(.dialog { "
    let (openAttr, st1) := findAttrPair el "open" "isOpen" cfg st
    st := st1
    let mut nd := 0
    if let some a := openAttr then
      nd := nd + 1
      o := o.raw "isOpen := "
      o := attrValueEmit cfg o a
    if let some a := el.attrs.find? (fun a => a.name == "modal") then
      if nd > 0 then o := o.raw ", "
      o := o.raw "modal := "
      o := attrValueEmit cfg o a
    o := o.raw " })"
  else if tag == "hr" then
    o := o.raw ".hr"
  else if tag == "img" then
    if !el.attrs.any (fun a => a.name == "src") then
      st := addErr cfg st el.startIdx "<img> needs src={url} or src=\"…\"" "tsx-attr"
    o := o.raw "(.image { src := "
    o := emitValueOr cfg o el "src" "\"\""
    o := o.raw ", alt := "
    o := emitValueOr cfg o el "alt" "\"\""
    for (name, field, values, fallback) in #[("fit", "fit", #["contain", "cover", "fill", "none", "scale-down"], "contain"), ("loading", "loading", #["eager", "lazy"], "eager"), ("decoding", "decoding", #["auto", "sync", "async"], "auto")] do
      let attr := (el.attrs.find? (fun a => a.name == name)).orElse fun _ =>
        if name == "fit" then el.attrs.find? (fun a => a.name == "objectFit") else none
      o := o.raw s!", {field} := "
      match attr with
      | none => o := o.raw ("." ++ fallback)
      | some a =>
        match a.kind with
        | .strAttr _ raw _ =>
          if !values.contains raw then st := addErr cfg st a.atIdx s!"unsupported {name} value {raw}" "tsx-attr"
          o := o.gen cfg.src ("." ++ (if raw == "scale-down" then "scaleDown" else raw)) a.atIdx
        | _ => o := attrValueEmit cfg o a
    for name in #["width", "height"] do
      if let some a := el.attrs.find? (fun a => a.name == name) then
        o := o.raw s!", {name} := some ("
        o := attrValueEmit cfg o a
        o := o.raw ")"
    o := o.raw " })"
  else if tag == "native-view" then
    if !el.attrs.any (fun a => a.name == "view") then st := addErr cfg st el.startIdx "<native-view> needs view=\"…\" or view={…}" "tsx-attr"
    o := o.raw "(.nativeView { viewType := "
    o := emitValueOr cfg o el "view" "\"\""
    o := o.raw ", properties := "
    o := emitValueOr cfg o el "props" "[]"
    o := o.raw " })"
  else if isSvgEl then
    let kind := if tag == "g" then "group" else tag
    o := o.raw ("(.svg { kind := ." ++ kind ++ ", attributes := [")
    let amap := if tag == "svg" then svgRootAttrMap else svgShapeAttrMap tag
    let mut canonicalKeys : Array String := #[]
    for a in el.attrs do
      if let some (_, key) := amap.find? (fun pair => pair.1 == a.name) then
        if canonicalKeys.contains key then
          st := addErr cfg st a.atIdx s!"<{tag}> sets {key} twice" "tsx-svg"
        canonicalKeys := canonicalKeys.push key
    let mut n := 0
    for a in el.attrs do
      if amap.any (fun pair => pair.1 == a.name) then
        let field := match a.name with
          | "stroke-width" => "strokeWidth" | "stroke-linecap" => "strokeLinecap" | "stroke-linejoin" => "strokeLinejoin"
          | "fill-opacity" => "fillOpacity" | "stroke-opacity" => "strokeOpacity"
          | "fill-rule" => "fillRule" | "clip-rule" => "clipRule" | "clip-path" => "clipPath"
          | "stop-color" => "stopColor" | "stop-opacity" => "stopOpacity"
          | other => other
        if n > 0 then o := o.raw ", "
        n := n + 1
        o := o.raw s!"(.{field}, "
        o := attrValueEmit cfg o a
        o := o.raw ")"
    if tag == "svg" && !el.attrs.any (fun a => a.name == "viewBox") then
      if n > 0 then o := o.raw ", "
      o := o.raw s!"(.viewBox, {leanString svgDefaultViewBox})"
    o := o.raw "] })"
  else o := o.raw ("(.container " ++ tagLean tag ++ ")")
  let (ariaLabelAttr, stAl) := findAttrPair el "aria-label" "ariaLabel" cfg st
  st := stAl
  let (ariaLabelledByAttr, stAlb) := findAttrPair el "aria-labelledby" "ariaLabelledBy" cfg st
  st := stAlb
  let labelAttr := if tag == "optgroup" then none else el.attrs.find? (fun a => a.name == "label")
  let hasLabelProp :=
    match labelAttr with
    | some a => some a
    | none =>
      match ariaLabelAttr with
      | some a@({ kind := .strAttr .., .. }) => some a
      | some a@({ name := "aria-label", .. }) => some a
      | _ => none
  if let some a := hasLabelProp then
    o := o.raw ", label := "
    o := attrValueEmit cfg o a
  else if (tag == "input" || tag == "textarea") && ariaLabelAttr.isNone && ariaLabelledByAttr.isNone && !el.attrs.any (fun a => a.name == "id") then
    st := addErr cfg st el.startIdx s!"<{tag}> needs label=\"…\" (its accessible name)" "tsx-attr"
  if let some a := el.attrs.find? (fun a => a.name == "disabled") then
    o := o.raw ", enabled := !("
    o := attrValueEmit cfg o a
    o := o.raw ")"
  else if let some a := el.attrs.find? (fun a => a.name == "enabled") then
    o := o.raw ", enabled := "
    o := attrValueEmit cfg o a
  o := o.raw ", bindings := .ofList ["
  let mut n := 0
  for (name, kind) in elementEventAttrs do
    if let some a := el.attrs.find? (fun a => a.name == name) then
      match a.kind with
      | .exprAttr .. => pure ()
      | _ => st := addErr cfg st a.atIdx s!"{name} takes an event handler expression" "tsx-attr"
      if n > 0 then o := o.raw ", "
      n := n + 1
      o := o.raw s!"⟨.{kind}, "
      o := attrValueEmit cfg o a
      o := o.raw "⟩"
  o := o.raw "]"
  if let some a := el.attrs.find? (fun a => a.name == "router") then
    o := o.raw ", router := some ("
    o := attrValueEmit cfg o a
    o := o.raw ")"
  if let some a := el.attrs.find? (fun a => a.name == "flip") then
    o := o.raw ", flip := some ("
    o := attrValueEmit cfg o a
    o := o.raw ")"
  else if let some a := el.attrs.find? (fun a => a.name == "flipId") then
    o := o.raw ", flip := some { identity := "
    o := attrValueEmit cfg o a
    o := o.raw " }"

  -- Emit typed `a11y : ViewApi.A11yProps` when any accessibility attribute is authored.
  let idAttr := if isSvgEl then none else el.attrs.find? (fun a => a.name == "id")
  let roleAttr := el.attrs.find? (fun a => a.name == "role")
  let tabIndexAttr := el.attrs.find? (fun a => a.name == "tabIndex")
  let focusCmdAttr := el.attrs.find? (fun a => a.name == "focusCommand")
  let (ariaDescribedByAttr, st1) := findAttrPair el "aria-describedby" "ariaDescribedBy" cfg st; st := st1
  let (ariaExpandedAttr, st2) := findAttrPair el "aria-expanded" "ariaExpanded" cfg st; st := st2
  let (ariaSelectedAttr, st3) := findAttrPair el "aria-selected" "ariaSelected" cfg st; st := st3
  let (ariaCheckedAttr, st4) := findAttrPair el "aria-checked" "ariaChecked" cfg st; st := st4
  let (ariaPressedAttr, st5) := findAttrPair el "aria-pressed" "ariaPressed" cfg st; st := st5
  let (ariaDisabledAttr, st6) := findAttrPair el "aria-disabled" "ariaDisabled" cfg st; st := st6
  let (ariaHiddenAttr, st7) := findAttrPair el "aria-hidden" "ariaHidden" cfg st; st := st7
  let (ariaLiveAttr, st8) := findAttrPair el "aria-live" "ariaLive" cfg st; st := st8
  let (ariaModalAttr, st9) := findAttrPair el "aria-modal" "ariaModal" cfg st; st := st9
  let (ariaControlsAttr, st10) := findAttrPair el "aria-controls" "ariaControls" cfg st; st := st10
  let (ariaCurrentAttr, st11) := findAttrPair el "aria-current" "ariaCurrent" cfg st; st := st11
  let hasAnyA11y := idAttr.isSome || roleAttr.isSome || tabIndexAttr.isSome || focusCmdAttr.isSome ||
    ariaLabelAttr.isSome || ariaLabelledByAttr.isSome || ariaDescribedByAttr.isSome ||
    ariaExpandedAttr.isSome || ariaSelectedAttr.isSome || ariaCheckedAttr.isSome ||
    ariaPressedAttr.isSome || ariaDisabledAttr.isSome || ariaHiddenAttr.isSome ||
    ariaLiveAttr.isSome || ariaModalAttr.isSome || ariaControlsAttr.isSome || ariaCurrentAttr.isSome
  if hasAnyA11y then
    o := o.raw ", a11y := { "
    let mut na := 0
    let pushSep (o : OutBuf) (na : Nat) : OutBuf := if na > 0 then o.raw ", " else o
    for (fname, attr?) in #[
      ("id", idAttr), ("ariaLabel", ariaLabelAttr), ("ariaLabelledBy", ariaLabelledByAttr),
      ("ariaDescribedBy", ariaDescribedByAttr), ("ariaControls", ariaControlsAttr)
    ] do
      if let some a := attr? then
        o := pushSep o na; na := na + 1
        o := o.raw s!"{fname} := "
        let (o1, stNext) := emitOptStringVal cfg st o a
        o := o1; st := stNext
    if let some a := roleAttr then
      o := pushSep o na; na := na + 1
      o := o.raw "role := "
      match a.kind with
      | .strAttr val _ vat =>
        let validRoles : Array String := #[
          "banner", "complementary", "contentinfo", "form", "main", "navigation", "region", "search",
          "alert", "alertdialog", "button", "checkbox", "combobox", "dialog", "gridcell", "link",
          "listbox", "menu", "menubar", "menuitem", "menuitemcheckbox", "menuitemradio", "option",
          "progressbar", "radio", "radiogroup", "scrollbar", "searchbox", "separator", "slider",
          "spinbutton", "status", "switch", "tab", "tablist", "tabpanel", "textbox", "timer",
          "tooltip", "tree", "treegrid", "treeitem", "article", "cell", "columnheader", "definition",
          "directory", "document", "feed", "figure", "group", "heading", "img", "list", "listitem",
          "math", "none", "note", "presentation", "row", "rowgroup", "rowheader", "table", "term",
          "toolbar", "log", "marquee"
        ]
        if validRoles.contains val then
          let ctor := if val == "switch" then ".«switch»" else "." ++ val
          o := o.gen cfg.src s!"some {ctor}" vat
        else
          st := addErr cfg st a.atIdx s!"unsupported ARIA role \"{val}\"" "tsx-attr"
          o := o.raw "none"
      | .exprAttr sub vat vend =>
        o := o.gen cfg.src "LakeportStyle.ToAriaRole.toAriaRole (" vat
        o := o.appendSub sub
        o := o.gen cfg.src ")" vend
      | .boolAttr =>
        st := addErr cfg st a.atIdx "role requires a value" "tsx-attr"
        o := o.raw "none"
    if let some a := tabIndexAttr then
      o := pushSep o na; na := na + 1
      o := o.raw "tabIndex := "
      match a.kind with
      | .strAttr val _ vat =>
        match parseIntLiteral? val with
        | some iv => o := o.gen cfg.src s!"some ({iv} : Int)" vat
        | none =>
          st := addErr cfg st a.atIdx s!"tabIndex must be an integer (got \"{val}\")" "tsx-attr"
          o := o.raw "none"
      | .exprAttr sub vat vend =>
        o := o.gen cfg.src "LakeportStyle.ToTabIndex.toTabIndex (" vat
        o := o.appendSub sub
        o := o.gen cfg.src ")" vend
      | .boolAttr =>
        st := addErr cfg st a.atIdx "tabIndex requires an integer value" "tsx-attr"
        o := o.raw "none"
    for (fname, attr?) in #[
      ("ariaExpanded", ariaExpandedAttr), ("ariaSelected", ariaSelectedAttr),
      ("ariaDisabled", ariaDisabledAttr), ("ariaHidden", ariaHiddenAttr),
      ("ariaModal", ariaModalAttr)
    ] do
      if let some a := attr? then
        o := pushSep o na; na := na + 1
        o := o.raw s!"{fname} := "
        let (o1, stNext) := emitOptBoolVal cfg st o a
        o := o1; st := stNext
    for (fname, attr?) in #[("ariaChecked", ariaCheckedAttr), ("ariaPressed", ariaPressedAttr)] do
      if let some a := attr? then
        o := pushSep o na; na := na + 1
        o := o.raw s!"{fname} := "
        match a.kind with
        | .boolAttr => o := o.gen cfg.src "some .true" a.atIdx
        | .strAttr val _ vat =>
          if val == "true" || val == "false" || val == "mixed" then
            o := o.gen cfg.src s!"some .{val}" vat
          else
            st := addErr cfg st a.atIdx s!"unsupported {a.name} value \"{val}\" (expected true, false, or mixed)" "tsx-attr"
            o := o.raw "none"
        | .exprAttr sub vat vend =>
          o := o.gen cfg.src "LakeportStyle.ToAriaTriState.toAriaTriState (" vat
          o := o.appendSub sub
          o := o.gen cfg.src ")" vend
    if let some a := ariaLiveAttr then
      o := pushSep o na; na := na + 1
      o := o.raw "ariaLive := "
      match a.kind with
      | .strAttr val _ vat =>
        if val == "off" || val == "polite" || val == "assertive" then
          o := o.gen cfg.src s!"some .{val}" vat
        else
          st := addErr cfg st a.atIdx s!"unsupported aria-live value \"{val}\" (expected off, polite, or assertive)" "tsx-attr"
          o := o.raw "none"
      | .exprAttr sub vat vend =>
        o := o.gen cfg.src "LakeportStyle.ToAriaLive.toAriaLive (" vat
        o := o.appendSub sub
        o := o.gen cfg.src ")" vend
      | .boolAttr =>
        st := addErr cfg st a.atIdx "aria-live requires a value" "tsx-attr"
        o := o.raw "none"
    if let some a := ariaCurrentAttr then
      o := pushSep o na; na := na + 1
      o := o.raw "ariaCurrent := "
      match a.kind with
      | .boolAttr => o := o.gen cfg.src "some .true" a.atIdx
      | .strAttr val _ vat =>
        let validCurr := #["false", "true", "page", "step", "location", "date", "time"]
        if validCurr.contains val then
          o := o.gen cfg.src s!"some .{val}" vat
        else
          st := addErr cfg st a.atIdx s!"unsupported aria-current value \"{val}\"" "tsx-attr"
          o := o.raw "none"
      | .exprAttr sub vat vend =>
        o := o.gen cfg.src "LakeportStyle.ToAriaCurrent.toAriaCurrent (" vat
        o := o.appendSub sub
        o := o.gen cfg.src ")" vend
    if let some a := focusCmdAttr then
      o := pushSep o na; na := na + 1
      o := o.raw "focusCommand := "
      o := attrValueEmit cfg o a
    o := o.raw " }"

  o := o.raw " } : ViewApi.ElementProps _ _)"
  return (o, st)


mutual
private partial def emitSlots (cfg : CompCfg) (st : CompState) (out : OutBuf) (el : TsxElem) :
    Except String (OutBuf × CompState) := do
  let parentIsComp :=
    match el.tag.toList with
    | c0 :: _ => c0.isUpper || el.tag.any (· == '.')
    | [] => false
  let mut curOut := out.gen cfg.src "[" el.startIdx
  let mut curSt := st
  let mut k : Nat := 0
  for ch in el.children do
    match ch with
    | .text raw atIdx _ =>
      let txt := jsxText raw
      if !txt.isEmpty then
        if k > 0 then curOut := curOut.raw ", "
        curOut := curOut.gen cfg.src ("LakeportStyle.textChild " ++ leanString txt) atIdx
        k := k + 1
    | .empty _ _ =>
      pure ()
    | .expr sub atIdx endIdx =>
      if k > 0 then curOut := curOut.raw ", "
      k := k + 1
      curOut := curOut.gen cfg.src "LakeportStyle.ToChildren.toChildren (" atIdx
      curOut := curOut.appendSub sub
      curOut := curOut.gen cfg.src ")" (endIdx - 1)
    | .elem subEl atIdx _ =>
      if subEl.tag == "" then
        if k > 0 then curOut := curOut.raw ", "
        k := k + 1
        curOut := curOut.gen cfg.src "LakeportStyle.ToChildren.toChildren (" atIdx
        let (oNext, stNext) ← emitElement cfg curSt curOut subEl
        curOut := oNext.raw ")"; curSt := stNext
      else
        if !parentIsComp && svgChildTags.contains subEl.tag then
          curSt := addErr cfg curSt (atIdx + 1)
            s!"<{subEl.tag}> must be inside <svg>, not <{el.tag}>" "tsx-svg"
          continue
        if k > 0 then curOut := curOut.raw ", "
        k := k + 1
        let keyed := subEl.attrs.any (fun a => a.name == "key")
        curOut := curOut.gen cfg.src (if keyed then "LakeportStyle.keyedChild " else "LakeportStyle.child ") atIdx
        let (oNext, stNext) ← emitElement cfg curSt curOut subEl
        curOut := oNext; curSt := stNext
  curOut := curOut.gen cfg.src "]" (el.endIdx - 1)
  return (curOut, curSt)

/-- Children of `<svg>` or an SVG container (`<g>`, `<defs>`, `<linearGradient>`, `<radialGradient>`, `<clipPath>`). -/
private partial def emitSvgSlots (cfg : CompCfg) (st : CompState) (out : OutBuf) (el : TsxElem) :
    Except String (OutBuf × CompState) := do
  let mut curOut := out.gen cfg.src "[" el.startIdx
  let mut curSt := st
  let mut k : Nat := 0
  for ch in el.children do
    match ch with
    | .text raw atIdx _ =>
      if !(jsxText raw).isEmpty then
        curSt := addErr cfg curSt atIdx
          s!"<{el.tag}> content must be {", ".intercalate (svgChildTags.toList.map (fun t => "<" ++ t ++ ">"))} elements, not text" "tsx-svg"
    | .empty _ _ =>
      pure ()
    | .expr sub atIdx endIdx =>
      if k > 0 then curOut := curOut.raw ", "
      k := k + 1
      curOut := curOut.gen cfg.src "LakeportStyle.ToChildren.toChildren (" atIdx
      curOut := curOut.appendSub sub
      curOut := curOut.gen cfg.src ")" (endIdx - 1)
    | .elem subEl atIdx _ =>
      let t := subEl.tag
      let isComp := match t.toList with
        | c0 :: _ => c0.isUpper || t.any (· == '.')
        | [] => false
      if !isComp && !svgChildTags.contains t then
        curSt := addErr cfg curSt (atIdx + 1)
          s!"unknown svg child <{t}> (supported inside <svg>: {", ".intercalate svgChildTags.toList})" "tsx-svg"
        continue
      if k > 0 then curOut := curOut.raw ", "
      k := k + 1
      let keyed := subEl.attrs.any (fun a => a.name == "key")
      curOut := curOut.gen cfg.src (if keyed then "LakeportStyle.keyedChild " else "LakeportStyle.child ") atIdx
      let (oNext, stNext) ← emitElement { cfg with inSvg := !isComp } curSt curOut subEl
      curOut := oNext; curSt := stNext
  curOut := curOut.gen cfg.src "]" (el.endIdx - 1)
  return (curOut, curSt)

private partial def emitElement (cfg : CompCfg) (st : CompState) (out : OutBuf) (el : TsxElem) :
    Except String (OutBuf × CompState) := do
  let tag := el.tag
  let atIdx := el.startIdx
  -- `inSvg` applies only to this element (a direct or spliced <svg>/<g>/<defs>/gradient/clipPath child)
  let inSvg := cfg.inSvg
  let cfg : CompCfg := { cfg with inSvg := false }
  let mut curSt := st
  if tag == "" then
    let mut curOut := out.gen cfg.src "(LakeportStyle.fragment " el.startIdx
    let (oSlots, stSlots) ← emitSlots cfg curSt curOut el
    curOut := oSlots.gen cfg.src ")" (el.endIdx - 1)
    curSt := stSlots
    let extraNl := unaccountedNewlines cfg.src el
    if extraNl > 0 then
      curOut := curOut.raw (String.ofList (List.replicate extraNl '\n'))
    return (curOut, curSt)
  -- Duplicate attribute check (each duplicate name reported once)
  let mut seenDup : Array String := #[]
  for i in [0:el.attrs.size] do
    let nm := el.attrs[i]!.name
    if !seenDup.contains nm then
      let cnt := (el.attrs.filter (fun a => a.name == nm)).size
      if cnt > 1 then
        seenDup := seenDup.push nm
        curSt := addErr cfg curSt atIdx s!"duplicate attribute {nm} on <{tag}>"

  let mut curOut := out
  let keyOpt := el.attrs.find? (fun a => a.name == "key")
  if let some keyAttr := keyOpt then
    curOut := curOut.gen cfg.src "(LakeportStyle.keyed " keyAttr.atIdx
    curOut := attrValueEmit cfg curOut keyAttr
    curOut := curOut.raw " "

  let isComponent :=
    match tag.toList with
    | c0 :: _ => c0.isUpper || tag.any (· == '.')
    | [] => false

  if isComponent then
    curOut := curOut.gen cfg.src ("(" ++ tag) (el.startIdx + 1)
    for a in el.attrs do
      if a.name == "key" then
        continue
      if !isValidLeanIdentAscii a.name then
        curSt := addErr cfg curSt a.atIdx s!"component props must be Lean identifiers (got {a.name})"
        continue
      curOut := curOut.gen cfg.src s!" ({a.name} := " a.atIdx
      curOut := attrValueEmit cfg curOut a
      curOut := curOut.raw ")"
    if !el.children.isEmpty then
      curOut := curOut.gen cfg.src " (children := LakeportStyle.Slots.mk " el.startIdx
      let (oSlots, stSlots) ← emitSlots cfg curSt curOut el
      curOut := oSlots; curSt := stSlots
      curOut := curOut.raw ")"
    curOut := curOut.gen cfg.src ")" (el.endIdx - 1)
  else if inSvg && !svgChildTags.contains tag then
    curSt := addErr cfg curSt (atIdx + 1)
      s!"unknown svg child <{tag}> (supported inside <svg>: {", ".intercalate svgChildTags.toList})" "tsx-svg"
    curOut := curOut.gen cfg.src "LakeportStyle.unknownElement" atIdx
  else if !(tags.contains tag || tag == "img" || tag == "native-view" || tag == "svg" || svgChildTags.contains tag) then
    curSt := addErr cfg curSt (atIdx + 1) s!"unknown element <{tag}>" "tsx-tag"
    curOut := curOut.gen cfg.src "LakeportStyle.unknownElement" atIdx
  else
    let allowed := if tag == "svg" then svgRootAttrMap.map (·.1)
      else if svgChildTags.contains tag then (svgShapeAttrMap tag).map (·.1)
      else if tag == "img" then imgAttrs
      else if tag == "native-view" then nativeViewAttrs
      else if tag == "input" || tag == "textarea" then inputAttrs
      else if tag == "a" then linkAttrs
      else if tag == "select" then selectAttrs
      else if tag == "option" then optionAttrs
      else if tag == "optgroup" then optgroupAttrs
      else if tag == "label" then labelAttrs
      else if tag == "form" then formAttrs
      else if tag == "dialog" then dialogAttrs
      else #[]
    let leaf := tag == "img" || tag == "input" || tag == "textarea" || tag == "hr" || svgShapeTags.contains tag
    if leaf then
      for ch in el.children do
        match ch with
        | .empty .. => pure ()
        | .text raw .. => if !(jsxText raw).isEmpty then curSt := addErr cfg curSt atIdx s!"<{tag}> takes no children" "tsx-attr"
        | _ => curSt := addErr cfg curSt atIdx s!"<{tag}> takes no children" "tsx-attr"
    if svgChildTags.contains tag then
      for name in svgShapeRequired tag do
        if !el.attrs.any (fun a => a.name == name) then curSt := addErr cfg curSt atIdx s!"<{tag}> needs {name}" "tsx-svg"
    curOut := curOut.gen cfg.src "(LakeportStyle.element " el.startIdx
    let (oStyle, stStyle) ← emitElementStyle cfg curSt curOut el allowed
    curOut := oStyle.raw " "; curSt := stStyle
    let (oProps, stProps) := emitElementProps cfg curSt curOut el
    curOut := oProps.raw " "; curSt := stProps
    if leaf then curOut := curOut.raw "[]"
    else if tag == "svg" || svgContainerTags.contains tag then
      let (oSlots, stSlots) ← emitSvgSlots cfg curSt curOut el
      curOut := oSlots; curSt := stSlots
    else if tag == "button" && el.children.isEmpty then
      if let some a := el.attrs.find? (fun a => a.name == "label") then
        curOut := curOut.raw "[LakeportStyle.textChild ("
        curOut := attrValueEmit cfg curOut a
        curOut := curOut.raw ")]"
      else curOut := curOut.raw "[]"
    else
      let (oSlots, stSlots) ← emitSlots cfg curSt curOut el
      curOut := oSlots; curSt := stSlots
    curOut := curOut.gen cfg.src ")" (el.endIdx - 1)

  if keyOpt.isSome then
    curOut := curOut.gen cfg.src ")" (el.endIdx - 1)

  let extraNl := unaccountedNewlines cfg.src el
  if extraNl > 0 then
    curOut := curOut.raw (String.ofList (List.replicate extraNl '\n'))

  return (curOut, curSt)
end

mutual
private partial def parseElement (cfg : CompCfg) (st : CompState) (start : Nat) :
    Except String (TsxElem × Nat × CompState) := do
  let chars := cfg.src.chars
  let n := chars.size
  if start >= n || chars[start]! != '<' then
    .error "expected a tag name"
  let mut curSt := st
  let mut attrs : Array TsxAttr := #[]
  let mut tag := ""
  let mut i : Nat := start
  let mut selfCloseEnd : Option Nat := none

  if startsWithAt chars start "<>" then
    tag := ""
    i := start + 2
  else
    let (parsedTag, afterTag) ← match parseTagName? chars (start + 1) with
      | some p => pure p
      | none => .error "expected a tag name"
    tag := parsedTag
    i := afterTag
    while true do
      let k := skipWsChars chars i
      if startsWithAt chars k "/>" then
        selfCloseEnd := some (k + 2)
        break
      if k < n && chars[k]! == '>' then
        i := k + 1
        break
      if k == i && !attrs.isEmpty then
        throw "expected whitespace before attribute"
      let (attrName, j0) ← match parseAttrName? chars k with
        | some p => pure p
        | none => throw s!"expected an attribute name, \"/>\" or \">\" in <{tag}>"
      let mut attrKind : AttrKind := .boolAttr
      let mut j := j0
      let j2 := skipWsChars chars j0
      if j2 < n && chars[j2]! == '=' then
        let j3 := skipWsChars chars (j2 + 1)
        if j3 < n && (chars[j3]! == '"' || chars[j3]! == '\'') then
          let q := chars[j3]!
          match findSubstrFrom chars (j3 + 1) (String.ofList [q]) with
          | none => throw "unterminated attribute string"
          | some e =>
            let raw := cfg.src.slice (j3 + 1) e
            attrKind := .strAttr (htmlUnescape raw) raw (j3 + 1)
            j := e + 1
        else if j3 < n && chars[j3]! == '{' then
          let (subOut, e, stNext) ← lowerCode { cfg with inSvg := false } curSt {} (j3 + 1) true
          curSt := stNext
          attrKind := .exprAttr subOut (j3 + 1) e
          j := e + 1
        else
          throw ("expected \"…\" or {…} after " ++ attrName ++ "=")
      attrs := attrs.push { name := attrName, atIdx := k, kind := attrKind }
      i := j

  if let some endPos := selfCloseEnd then
    return (TsxElem.mk tag attrs #[] start endPos true, endPos, curSt)

  let mut children : Array TsxChild := #[]
  while true do
    if i >= n then
      throw (if tag == "" then "unclosed fragment <>" else s!"unclosed <{tag}>")
    if startsWithAt chars i "</" then
      let k1 := skipWsChars chars (i + 2)
      if k1 < n && chars[k1]! == '>' then
        if tag != "" then
          curSt := addErr cfg curSt i s!"closing tag </> does not match <{tag}>"
        let endPos := k1 + 1
        return (TsxElem.mk tag attrs children start endPos false, endPos, curSt)
      let (closeTag, afterCloseName) ← match parseTagName? chars k1 with
        | some p => pure p
        | none => throw "malformed closing tag"
      let k2 := skipWsChars chars afterCloseName
      if k2 >= n || chars[k2]! != '>' then
        throw "malformed closing tag"
      if closeTag != tag then
        let openDisp := if tag == "" then "<>" else s!"<{tag}>"
        curSt := addErr cfg curSt i s!"closing tag </{closeTag}> does not match {openDisp}"
      let endPos := k2 + 1
      return (TsxElem.mk tag attrs children start endPos false, endPos, curSt)
    let c := chars[i]!
    if c == '<' then
      if i + 1 < n && (isAsciiAlpha chars[i + 1]! || chars[i + 1]! == '>') then
        let (subEl, j, stNext) ← parseElement { cfg with inSvg := false } curSt i
        curSt := stNext
        children := children.push (.elem subEl i j)
        i := j
      else
        throw s!"unexpected \"<\" in children of <{tag}> (use &lt;)"
    else if c == '{' then
      let (subOut, e, stNext) ← lowerCode { cfg with inSvg := (tag == "svg") } curSt {} (i + 1) true
      curSt := stNext
      let inner := cfg.src.slice (i + 1) e
      if isOnlyCommentsAndWs inner then
        children := children.push (.empty i (e + 1))
      else
        children := children.push (.expr subOut i (e + 1))
      i := e + 1
    else if c == '}' then
      throw s!"unexpected \"}\" in children of <{tag}>"
    else
      let textStart := i
      while i < n && chars[i]! != '<' && chars[i]! != '{' && chars[i]! != '}' do
        i := i + 1
      children := children.push (.text (cfg.src.slice textStart i) textStart i)

  throw (if tag == "" then "unclosed fragment <>" else s!"unclosed <{tag}>")

private partial def lowerCode (cfg : CompCfg) (st : CompState) (out : OutBuf)
    (startIdx : Nat) (stopBrace : Bool) : Except String (OutBuf × Nat × CompState) := do
  let chars := cfg.src.chars
  let n := chars.size
  let mut curOut := out
  let mut curSt := st
  let mut i := startIdx
  let mut depth : Array Char := #[]
  let mut prev := "start"
  let mut cxDepth : Option Nat := none
  let mut pendingCx := false
  let mut seg := startIdx

  while i < n do
    let c := chars[i]!
    if c == ' ' || c == '\t' || c == '\r' || c == '\n' then
      i := i + 1
      continue
    if startsWithAt chars i "--" then
      while i < n && chars[i]! != '\n' do
        i := i + 1
      continue
    if startsWithAt chars i "/-" then
      i ← skipBlockComment chars i
      continue
    if c == '"' then
      let j ← skipString chars i
      if let some cd := cxDepth then
        if depth.size >= cd then
          if i > seg then curOut := curOut.verbatim cfg.src seg i
          let (oNext, stNext) ← emitGlobalClasses cfg curSt curOut i j
          curOut := oNext; curSt := stNext
          seg := j
      i := j
      prev := "str"
      continue
    if (c == 's' || c == 'm' || c == 'f' || c == 'r') && startsWithAt chars (i + 1) "!\"" &&
        (i == 0 || !isIdentCont chars[i - 1]!) then
      i ← skipInterp chars (i + 2)
      prev := "str"
      continue
    if c == 'r' && (startsWithAt chars i "r\"" || startsWithAt chars i "r#") &&
        (i == 0 || !isIdentCont chars[i - 1]!) then
      let mut hEnd := i + 1
      while hEnd < n && chars[hEnd]! == '#' do
        hEnd := hEnd + 1
      if hEnd < n && chars[hEnd]! == '"' then
        let hashes := cfg.src.slice (i + 1) hEnd
        let closing := "\"" ++ hashes
        match findSubstrFrom chars (hEnd + 1) closing with
        | none => throw "unterminated raw string"
        | some k =>
          i := k + closing.length
          prev := "str"
          continue
    if c == '\'' && (i == 0 || !isIdentCont chars[i - 1]!) then
      if let some k := charLiteralEnd? chars i then
        i := k
        prev := "str"
        continue
    if isIdentStart c || c == '«' then
      let j := identEnd chars i
      let word := cfg.src.slice i j
      pendingCx := (word == "cx" || word == "LakeportStyle.cx")
      if word == "tw" || word == "tw!" then
        let mut k := j
        while k < n && (chars[k]! == ' ' || chars[k]! == '\t') do
          k := k + 1
        if k < n && chars[k]! == '"' then
          if i > seg then curOut := curOut.verbatim cfg.src seg i
          let e ← skipString chars k
          let (oNext, stNext) ← emitGlobalClasses cfg curSt curOut k e
          curOut := oNext; curSt := stNext
          seg := e
          i := e
          prev := "close"
          continue
      else if !pendingCx then
        if word.any (· == '.') then
          let head := (word.splitOn ".")[0]!
          if curSt.bindings.any (fun b => b.name == head) then
            curSt := checkBindingRef cfg curSt i word
      prev := if keywordExprPrev.contains word then "kw" else "ident"
      i := j
      continue
    if '0' <= c && c <= '9' then
      i := scanNumberEnd chars i
      prev := "num"
      continue
    if isTsxStart chars i prev then
      let savedSt := curSt
      match parseElement cfg curSt i with
      | .ok (elem, j, stAfterParse) =>
        if i > seg then curOut := curOut.verbatim cfg.src seg i
        let (oElem, stAfterEmit) ← emitElement cfg stAfterParse curOut elem
        curOut := oElem; curSt := stAfterEmit
        seg := j
        i := j
        prev := "close"
        continue
      | .error e =>
        curSt := savedSt
        if prev == "ident" || prev == "num" || prev == "close" || prev == "str" then
          i := i + 1
          prev := "op"
          continue
        else
          throw e
    if c == '(' || c == '[' || c == '{' then
      depth := depth.push c
      if c == '[' && pendingCx then
        cxDepth := some depth.size
      pendingCx := false
      i := i + 1
      prev := "open"
      continue
    if c == ')' || c == ']' || c == '}' then
      if depth.isEmpty then
        if c == '}' && stopBrace then
          if i > seg then curOut := curOut.verbatim cfg.src seg i
          return (curOut, i, curSt)
        curSt := addErr cfg curSt i s!"unbalanced '{c}'"
        i := i + 1
        continue
      if cxDepth == some depth.size && c == ']' then
        cxDepth := none
      depth := depth.pop
      i := i + 1
      prev := "close"
      continue
    pendingCx := false
    i := i + 1
    prev := "op"

  if stopBrace then
    throw "unterminated {…} splice"
  if i > seg then curOut := curOut.verbatim cfg.src seg i
  return (curOut, i, curSt)
end

/-! ## Header Parsing (`import` + `import_css`) -/

private def countSubstr (haystack needle : String) : Nat :=
  let h := haystack.toList.toArray
  let p := needle.toList.toArray
  if p.isEmpty || p.size > h.size then 0
  else Id.run do
    let mut cnt : Nat := 0
    let mut i : Nat := 0
    while i + p.size <= h.size do
      let mut ok := true
      for k in [0:p.size] do
        if h[i + k]! != p[k]! then ok := false; break
      if ok then
        cnt := cnt + 1
        i := i + p.size
      else
        i := i + 1
    return cnt

private def matchImportCssLine? (line : String) : Option (String × String × String) := Id.run do
  -- Matches `^(\s*)import_css\s+([A-Za-z_][A-Za-z0-9_]*)\s+from\s+"([^"]+)"\s*(--.*)?$`
  let cs := line.toList.toArray
  let n := cs.size
  let mut i : Nat := 0
  while i < n && (cs[i]! == ' ' || cs[i]! == '\t') do
    i := i + 1
  let leadWs := String.ofList (cs.extract 0 i).toList
  if !startsWithAt cs i "import_css" then return none
  i := i + 10
  if i >= n || !(cs[i]! == ' ' || cs[i]! == '\t') then return none
  while i < n && (cs[i]! == ' ' || cs[i]! == '\t') do
    i := i + 1
  if i >= n || !(isAsciiAlpha cs[i]! || cs[i]! == '_') then return none
  let nameStart := i
  i := i + 1
  while i < n && (isAsciiAlnum cs[i]! || cs[i]! == '_') do
    i := i + 1
  let bindName := String.ofList (cs.extract nameStart i).toList
  if i >= n || !(cs[i]! == ' ' || cs[i]! == '\t') then return none
  while i < n && (cs[i]! == ' ' || cs[i]! == '\t') do
    i := i + 1
  if !startsWithAt cs i "from" then return none
  i := i + 4
  if i >= n || !(cs[i]! == ' ' || cs[i]! == '\t') then return none
  while i < n && (cs[i]! == ' ' || cs[i]! == '\t') do
    i := i + 1
  if i >= n || cs[i]! != '"' then return none
  let pathStart := i + 1
  i := pathStart
  while i < n && cs[i]! != '"' do
    i := i + 1
  if i >= n || i == pathStart then return none
  let relPath := String.ofList (cs.extract pathStart i).toList
  i := i + 1
  while i < n && (cs[i]! == ' ' || cs[i]! == '\t' || cs[i]! == '\r') do
    i := i + 1
  if i < n && !startsWithAt cs i "--" then return none
  return some (leadWs, bindName, relPath)

private def isImportCssKeywordLine (line : String) : Bool :=
  let t := strTrimStart line
  t == "import_css" || t.startsWith "import_css " || t.startsWith "import_css\t"

private def matchImportLine? (line : String) : Option (Nat × String) := Id.run do
  let cs := line.toList.toArray
  let n := cs.size
  let mut i : Nat := 0
  while i < n && (cs[i]! == ' ' || cs[i]! == '\t') do
    i := i + 1
  if !startsWithAt cs i "import" then return none
  i := i + 6
  if i >= n || !(cs[i]! == ' ' || cs[i]! == '\t') then return none
  while i < n && (cs[i]! == ' ' || cs[i]! == '\t') do
    i := i + 1
  return some (i, String.ofList (cs.extract i n).toList)

private def resolveCssRelPath (lpPath : System.FilePath) (rel : String) : System.FilePath := Id.run do
  let baseDir := match lpPath.parent with
    | some p => p.toString.replace "\\" "/"
    | none => "."
  let relNorm := rel.replace "\\" "/"
  let combined := if baseDir == "." || baseDir.isEmpty then relNorm else baseDir ++ "/" ++ relNorm
  let (drivePrefix, rest) : String × String :=
    if combined.length >= 2 && (combined.toList[0]!).isAlpha && combined.toList[1]! == ':' then
      (strTake combined 2, strDrop combined 2)
    else
      ("", combined)
  let isAbs := !drivePrefix.isEmpty || rest.startsWith "/"
  let parts := rest.splitOn "/"
  let mut stack : Array String := #[]
  for seg in parts do
    if seg.isEmpty || seg == "." then
      continue
    else if seg == ".." then
      if !stack.isEmpty && stack.back! != ".." then
        stack := stack.pop
      else if !isAbs then
        stack := stack.push ".."
    else
      stack := stack.push seg
  if !drivePrefix.isEmpty then
    return System.FilePath.mk (drivePrefix ++ "/" ++ "/".intercalate stack.toList)
  else if isAbs then
    return System.FilePath.mk ("/" ++ "/".intercalate stack.toList)
  else if stack.isEmpty then
    return System.FilePath.mk "."
  else
    return System.FilePath.mk ("/".intercalate stack.toList)

private def buildBindingAliases (exports : Array (String × String)) : Array (String × String) := Id.run do
  let mut aliases : Array (String × String) := #[]
  for (cls, flat) in exports do
    if let some idx := aliases.findIdx? (fun (k, _) => k == cls) then
      aliases := aliases.set! idx (cls, flat)
    else
      aliases := aliases.push (cls, flat)
  for (cls, flat) in exports do
    let a := camel cls
    if a != cls && !aliases.any (fun (k, _) => k == a) then
      aliases := aliases.push (a, flat)
  return aliases

/-! ## Public `.lp` Lowering Entry Point -/

/-- Lower an `.lp` TSX source string into pure Lean 4 source + source-map segments + diagnostics. -/
def lower (src : String) (lpPath : System.FilePath)
    (loadLocalCss : System.FilePath → String → IO (Except CliError Sheet))
    (knownGlobalTokens : Option (Array String) := none)
    (precheck : Bool := true)
    (globalCheckFn : Option (String → Bool) := none)
    (moduleName : String := "") : IO LpResult := do
  let srcObj := mkSrc src
  let pathStr := lpPath.toString
  let modName :=
    if !moduleName.isEmpty then moduleName
    else lpPath.fileStem.getD pathStr
  let globalCheck : String → Bool :=
    match globalCheckFn with
    | some fn => fn
    | none =>
      match knownGlobalTokens with
      | some allowed => fun tok => allowed.contains tok
      | none => fun _ => true
  let cfg : CompCfg := {
    src := srcObj
    path := pathStr
    moduleName := modName
    globalCheck := globalCheck
    precheck := precheck
  }

  let lines := (src.splitOn "\n").toArray
  let mut st : CompState := {}
  let mut lastHeaderIdx : Option Nat := none
  let mut inBlock : Int := 0
  let mut offs : Nat := 0

  for idx in [0:lines.size] do
    let line := lines[idx]!
    let lineLen := line.toList.length
    let s := strTrim line
    if inBlock > 0 then
      inBlock := inBlock + Int.ofNat (countSubstr s "/-") - Int.ofNat (countSubstr s "-/")
      if inBlock < 0 then inBlock := 0
      offs := offs + lineLen + 1
      continue
    if s.isEmpty || s.startsWith "--" then
      offs := offs + lineLen + 1
      continue
    if s.startsWith "/-" then
      inBlock := Int.ofNat (countSubstr s "/-") - Int.ofNat (countSubstr s "-/")
      if inBlock < 0 then inBlock := 0
      offs := offs + lineLen + 1
      continue
    if let some (leadWs, bindName, rel) := matchImportCssLine? line then
      let atIdx := offs + leadWs.toList.length
      if st.bindings.any (fun b => b.name == bindName) then
        st := addErr cfg st atIdx s!"duplicate import_css binding {bindName}"
      let quoteOff := match findSubstrFrom line.toList.toArray 0 "\"" with
        | some q => offs + q
        | none => atIdx
      let mut binding : CssBinding := {
        name := bindName
        path := rel
        line := idx + 1
        col := leadWs.toList.length + 1
      }
      if !rel.endsWith ".css" then
        st := addErr cfg st quoteOff "import_css expects a .css file" "css-import"
      else
        let cssPath := resolveCssRelPath lpPath rel
        match ← loadLocalCss cssPath bindName with
        | .ok sheet =>
          let aliases := buildBindingAliases sheet.exports
          binding := { binding with sheet := some sheet, aliases := aliases }
        | .error (.cssError cpath cline ccol cmsg) =>
          st := { st with diags := st.diags.push {
            file := cpath, line := cline, col := ccol, message := cmsg, code := "css-parse"
          } }
        | .error err =>
          st := addErr cfg st quoteOff err.toString "css-import"
      if let some exIdx := st.bindings.findIdx? (fun b => b.name == bindName) then
        st := { st with bindings := st.bindings.set! exIdx binding }
      else
        st := { st with bindings := st.bindings.push binding }
      lastHeaderIdx := some idx
      offs := offs + lineLen + 1
      continue
    if isImportCssKeywordLine line then
      let wsLen := lineLen - (strTrimStart line).toList.length
      st := addErr cfg st (offs + wsLen) "malformed import_css (expected: import_css Name from \"./File.css\")"
      lastHeaderIdx := some idx
      offs := offs + lineLen + 1
      continue
    if let some (bodyStart, bodyFull) := matchImportLine? line then
      let bodyNoComment := (bodyFull.splitOn "--")[0]!
      for (nm, relOff) in classTokens bodyNoComment 0 do
        if nm != "all" && nm != "public" && nm != "meta" then
          st := { st with imports := st.imports.push (nm, idx + 1, bodyStart + relOff + 1) }
      lastHeaderIdx := some idx
      offs := offs + lineLen + 1
      continue
    break

  let headerLinesCount : Nat := match lastHeaderIdx with | some h => h + 1 | none => 0
  let mut headerEnd : Nat := 0
  for k in [0:headerLinesCount] do
    headerEnd := headerEnd + lines[k]!.toList.length + 1

  let mut bodyOut : OutBuf := {}
  if headerEnd < srcObj.chars.size || srcObj.chars.isEmpty then
    match lowerCode cfg st bodyOut headerEnd false with
    | .ok (bOut, _, stAfterBody) =>
      bodyOut := bOut
      st := stAfterBody
    | .error msg =>
      st := addErr cfg st headerEnd msg "tsx-syntax"

  -- Assemble header: verbatim `import` lines, blanked `import_css` lines, preamble on last header line
  let mut headOut : OutBuf := {}
  let hasLakeportStyle := st.imports.any (fun (m, _, _) => m == "LakeportStyle")
  let extraImports : Array String := if hasLakeportStyle then #[] else #["LakeportStyle"]

  let mut pre : Array String := #[]
  for b in st.bindings do
    let sortedAliases := b.aliases.qsort (fun x y => Toolchain.byteLt x.1 y.1)
    for (member, flat) in sortedAliases do
      match guillemet member with
      | .ok g =>
        pre := pre.push s!"private def {b.name}.{g} : LakeportStyle.ClassName := LakeportStyle.ClassName.ofCss {leanString flat}"
      | .error e =>
        st := addErr cfg st 0 e
  let sortedGlobals := st.globalTokens.qsort Toolchain.byteLt
  for tok in sortedGlobals do
    match guillemet tok with
    | .ok g =>
      pre := pre.push s!"private def AppCss.{g} : LakeportStyle.ClassName := LakeportStyle.ClassName.ofCss {leanString tok}"
    | .error e =>
      st := addErr cfg st 0 e

  match lastHeaderIdx with
  | some lastIdx =>
    let mut hOffs : Nat := 0
    for idx in [0 : lastIdx + 1] do
      let line := lines[idx]!
      let lineChars := line.toList.toArray
      let lineLen := lineChars.size
      let isCss := isImportCssKeywordLine line
      let isLast := idx == lastIdx
      if !isCss then
        let mut stopLen := lineLen
        if isLast && (strTrimStart line).startsWith "import" then
          if let some commentPos := findSubstrFrom lineChars 0 "--" then
            let beforeComment := String.ofList (lineChars.extract 0 commentPos).toList
            stopLen := (strTrimEnd beforeComment).toList.length
        headOut := headOut.verbatim srcObj hOffs (hOffs + stopLen)
      if isLast then
        let mut adds : Array String := #[]
        if !extraImports.isEmpty then
          adds := adds.push (" ".intercalate (extraImports.toList.map ("import " ++ ·)))
        adds := adds ++ pre
        if !adds.isEmpty then
          let pfx := if isCss then "" else " "
          headOut := headOut.gen srcObj (pfx ++ " ".intercalate adds.toList) hOffs
      if isLast then
        for (_, decl) in st.nodeStyles do
          headOut := headOut.appendSub decl
      if hOffs + lineLen < srcObj.chars.size then
        headOut := headOut.raw "\n"
      hOffs := hOffs + lineLen + 1
  | none =>
    let impStr := " ".intercalate ((if extraImports.isEmpty then #["LakeportStyle"] else extraImports).toList.map ("import " ++ ·))
    let preStr := if pre.isEmpty then "" else " " ++ " ".intercalate pre.toList
    headOut := headOut.gen srcObj (impStr ++ preStr ++ " ") 0
    for (_, decl) in st.nodeStyles do
      headOut := headOut.appendSub decl
    headOut := headOut.raw " "

  -- Merge `headOut` + `bodyOut` preserving exact line count `(lean.splitOn "\n").length == (src.splitOn "\n").length`
  let fullText := headOut.render ++ bodyOut.render
  let mut allSegs := headOut.segments
  for s in bodyOut.segments do
    let gl := s.genLine + headOut.line - 1
    let gc := s.genCol + (if s.genLine == 1 then headOut.col else 0)
    allSegs := allSegs.push { s with genLine := gl, genCol := gc }

  let srcLineCount := (src.splitOn "\n").length
  let genLineCount := (fullText.splitOn "\n").length
  if srcLineCount != genLineCount then
    st := { st with diags := st.diags.push {
      file := pathStr, line := 1, col := 1,
      message := s!"internal: generated line count {genLineCount} differs from source {srcLineCount}",
      code := "internal", severity := "warning"
    } }

  let finalLean := fullText ++ s!"\n/- Generated by lakeport lp_tsx (module {modName}). Do not edit. -/\n"
  return {
    lean := finalLean
    segments := allSegs
    diagnostics := st.diags
    imports := st.imports
    css := st.bindings
    globalClasses := st.globalsUsed
    headerLines := headerLinesCount
  }

/-! ## Source-Map Serialization, Position Reverse-Mapping & Diagnostic Hints -/

/-- Map `(genLine, genCol0)` (1-based line, 0-based column, as emitted by `lean --json`)
    back to 1-based `(srcLine, srcCol1)` in `.lp`. -/
def mapPosition0 (segments : Array Segment) (genLine : Nat) (genCol0 : Nat) : Nat × Nat := Id.run do
  let mut best : Option Segment := none
  for seg in segments do
    if seg.genLine < genLine || (seg.genLine == genLine && seg.genCol <= genCol0) then
      match best with
      | none => best := some seg
      | some b =>
        if seg.genLine > b.genLine || (seg.genLine == b.genLine && seg.genCol >= b.genCol) then
          best := some seg
  match best with
  | none => return (genLine, genCol0 + 1)
  | some b =>
    if b.verbatim != 0 && b.genLine == genLine then
      return (b.srcLine, b.srcCol + (genCol0 - b.genCol) + 1)
    else
      return (b.srcLine, b.srcCol + 1)

/-- Map 1-based `(genLine, genCol1)` in generated `.lean` back to 1-based `(srcLine, srcCol1)` in `.lp`. -/
def mapPosition (segments : Array Segment) (genLine : Nat) (genCol1 : Nat) : Nat × Nat :=
  mapPosition0 segments genLine (genCol1 - 1)

/-- Write `.lean.map.json` source map file. -/
def writeMap (path : System.FilePath) (segments : Array Segment)
    (source : String := "") (generated : String := "") (moduleName : String := "") : IO Unit := do
  if let some par := path.parent then
    IO.FS.createDirAll par
  let obj := Lean.Json.mkObj [
    ("version", .num 1),
    ("module", .str moduleName),
    ("source", .str source),
    ("generated", .str generated),
    ("columns", .str "generated 0-based; source 0-based (diagnostics print 1-based)"),
    ("segments", .arr (segments.map Segment.toJson))
  ]
  IO.FS.writeFile path (obj.compress ++ "\n")

/-- Read `Array Segment` back from a `.lean.map.json` source map file. -/
def readMap (path : System.FilePath) : IO (Array Segment) := do
  let raw ← IO.FS.readFile path
  let j ← match Lean.Json.parse raw with
    | .ok v => pure v
    | .error e => throw <| IO.userError s!"source map JSON error in {path}: {e}"
  let segArr ← match j with
    | .arr xs => pure xs
    | .obj _ =>
      match j.getObjVal? "segments" with
      | .ok (.arr xs) => pure xs
      | _ => throw <| IO.userError s!"source map {path}: missing 'segments' array"
    | _ => throw <| IO.userError s!"source map {path}: expected JSON object or array"
  let mut out : Array Segment := #[]
  for item in segArr do
    match item with
    | .arr #[gL, gC, sL, sC, vb] =>
      match gL.getNat?, gC.getNat?, sL.getNat?, sC.getNat?, vb.getNat? with
      | .ok gl, .ok gc, .ok sl, .ok sc, .ok v =>
        out := out.push { genLine := gl, genCol := gc, srcLine := sl, srcCol := sc, verbatim := v }
      | _, _, _, _, _ => throw <| IO.userError s!"source map {path}: segment entries must be non-negative integers"
    | _ => throw <| IO.userError s!"source map {path}: expected 5-element segment array"
  return out

private def containsSubstr (s sub : String) : Bool :=
  (findSubstrFrom s.toList.toArray 0 sub).isSome

private def extractUnknownIdent? (msg : String) : Option String := Id.run do
  let cs := msg.toList.toArray
  for pfx in #["Unknown identifier `", "unknown identifier `"] do
    if let some pos := findSubstrFrom cs 0 pfx then
      let start := pos + pfx.toList.length
      if let some endTick := findSubstrFrom cs start "`" then
        return some (String.ofList (cs.extract start endTick).toList)
  return none

/-- Extract the dotted constructor name (without the leading `.`) from Lean's
    `Invalid dotted identifier notation: The expected type of `.foo` ...` diagnostic. -/
private def extractDottedCtor? (msg : String) : Option String := Id.run do
  let cs := msg.toList.toArray
  let mut i : Nat := 0
  while i < cs.size do
    match findSubstrFrom cs i "`." with
    | none => break
    | some pos =>
      let start := pos + 2
      match findSubstrFrom cs start "`" with
      | none => break
      | some endTick =>
        let raw := String.ofList (cs.extract start endTick).toList
        if !raw.isEmpty && raw.toList.all (fun c => c.isAlphanum || c == '_' || c == '.' || c == '\'') then
          return some raw
        i := endTick + 1
  return none

private def isConcreteTypeIdent (s : String) : Bool :=
  match s.toList with
  | [] => false
  | c0 :: rest =>
    (c0.isAlpha || c0 == '_') &&
    !s.startsWith "?" &&
    s != "Type" && s != "Sort" && s != "Prop" && s != "of" && s != "is" && s != "could" &&
    rest.all (fun c => c.isAlphanum || c == '_' || c == '.' || c == '\'')

/-- Best-effort extraction of a concrete expected type name from a Lean elaboration message
    (ignoring metavariables like `?m.123` and universe sorts). -/
private def extractExpectedType? (msg : String) : Option String := Id.run do
  let cs := msg.toList.toArray
  for marker in #["expected type\n  ", "expected type `", "to have type\n  ", "to have type `", "expected type is\n  ", "expected type is `"] do
    if let some pos := findSubstrFrom cs 0 marker then
      let mut j := pos + marker.toList.length
      while j < cs.size && (cs[j]! == ' ' || cs[j]! == '\t') do
        j := j + 1
      let start := j
      while j < cs.size && (cs[j]!.isAlphanum || cs[j]! == '_' || cs[j]! == '.' || cs[j]! == '\'' || cs[j]! == '?') do
        j := j + 1
      if j > start then
        let tok := String.ofList (cs.extract start j).toList
        if isConcreteTypeIdent tok then
          return some tok
  return none

/-- One rule in the table-driven diagnostic hint layer for Lean / `.lp` / toolchain errors. -/
structure DiagHintRule where
  id : String
  patterns : Array String
  build : String → Array CssBinding → Option String

/-- Table-driven hint rules evaluated in priority order. Each rule produces a concise,
    actionable hint pointing to the matching `lakeport docs <slug>` page (or setup command). -/
def diagHintTable : Array DiagHintRule := #[
  {
    id := "to-children-key"
    patterns := #["ToChildren (List ", "ToChildren (Array "]
    build := fun _ _ =>
      some "a mapped list of elements needs key={…} on each element (KeyedView); unkeyed List/Array (StyledView …) children have no ToChildren instance; see `lakeport docs virtual-lists`."
  },
  {
    id := "css-unknown-ident"
    patterns := #["Unknown identifier `", "unknown identifier `"]
    build := fun msg cssBindings =>
      match extractUnknownIdent? msg with
      | some ident =>
        if ident.startsWith "AppCss." then
          some "unknown CSS class: not defined by the global stylesheet and not a supported utility; see `lakeport docs lpcss`."
        else if ident.any (· == '.') then
          let head := (ident.splitOn ".")[0]!
          match cssBindings.find? (fun b => b.name == head) with
          | some b => some s!"{ident} is not a class of {b.path}; see `lakeport docs lpcss`."
          | none => none
        else
          none
      | none => none
  },
  {
    id := "dotted-identifier"
    patterns := #["Invalid dotted identifier notation", "invalid dotted identifier notation"]
    build := fun msg _ =>
      let ctor := (extractDottedCtor? msg).getD "inbox"
      match extractExpectedType? msg with
      | some ty =>
        some s!"Qualify the constructor (`{ty}.{ctor}`) or ascribe the type (`(.{ctor} : {ty})`); see `lakeport docs lp-elaboration-errors`."
      | none =>
        some s!"Qualify the constructor (e.g. `Route.{ctor}`) or ascribe the type (e.g. `(.{ctor} : Route)`), replacing `Route` with the expected inductive type; see `lakeport docs lp-elaboration-errors`."
  },
  {
    id := "type-mismatch"
    patterns := #["Type mismatch", "type mismatch"]
    build := fun _ _ =>
      some "Check expected vs. actual type (in `.lp` elements, verify `ClassName`, `KeyedView` with `key={…}`, or add an explicit type annotation); see `lakeport docs lp-elaboration-errors`."
  },
  {
    id := "failed-to-synthesize"
    patterns := #["failed to synthesize", "Failed to synthesize"]
    build := fun _ _ =>
      some "Missing typeclass instance (add `deriving DecidableEq, Repr`, import the instance module, or add `key={…}` for `ToChildren`); see `lakeport docs lp-elaboration-errors`."
  },
  {
    id := "unknown-identifier"
    patterns := #["Unknown identifier `", "unknown identifier `"]
    build := fun _ _ =>
      some "Import the defining module, open its namespace, or qualify the identifier; see `lakeport docs lp-elaboration-errors`."
  },
  {
    id := "heartbeat-timeout"
    patterns := #["maximum number of heartbeats", "deterministic) timeout"]
    build := fun _ _ =>
      some "Elaboration or proof hit the heartbeat limit; factor large `match`/views into helper defs and keep proofs opt-in; see `lakeport docs tactic-recipes` and `lakeport docs proofs-opt-in`."
  },
  {
    id := "termination-failure"
    patterns := #["fail to show termination for"]
    build := fun _ _ =>
      some "Add a `termination_by` measure, recurse structurally, or mark non-proof helpers `partial`; see `lakeport docs tactic-recipes` and `lakeport docs proofs-opt-in`."
  },
  {
    id := "tactic-failure"
    patterns := #[
      "Tactic `split` failed",
      "Tactic `rewrite` failed",
      "`simp` made no progress",
      "omega could not prove",
      "unsolved goals",
      "Tactic `"
    ]
    build := fun _ _ =>
      some "App code compiles without proofs; keep proofs opt-in or apply the common state-machine tactic patterns; see `lakeport docs tactic-recipes` and `lakeport docs proofs-opt-in`."
  },
  {
    id := "elan-no-default-toolchain"
    patterns := #["no default toolchain configured", "elan default"]
    build := fun _ _ =>
      some "No default Lean/elan toolchain is configured; run `lakeport setup` (or `lakeport doctor --fix`) to configure the managed toolchain; see `lakeport setup --help`."
  },
  {
    id := "object-file-format"
    patterns := #["Invalid/Unsupported object file format", "Std.o':", "file format not recognized"]
    build := fun _ _ =>
      some "Object file target/architecture mismatch (e.g. host `.o` mixed with Wasm/native target); clean `.lakeport/` build caches and run `lakeport doctor` / `lakeport setup`; see `lakeport setup --help`."
  }
]

/-- Look up the first matching structured hint text (without `[lakeport: ...]` wrapper) for `msg`. -/
def diagHintText? (msg : String) (cssBindings : Array CssBinding := #[]) : Option String := Id.run do
  for rule in diagHintTable do
    if rule.patterns.any (fun p => containsSubstr msg p) then
      if let some h := rule.build msg cssBindings then
        return some h
  return none

/-- Return Lakeport legacy inline hint suffix for CSS / `ToChildren` Lean compiler error messages. -/
def diagHint (msg : String) (cssBindings : Array CssBinding := #[]) : String :=
  if containsSubstr msg "ToChildren (List " || containsSubstr msg "ToChildren (Array " then
    " [lakeport: a mapped list of elements needs key={…} on each element (KeyedView); unkeyed List/Array (StyledView …) children have no ToChildren instance]"
  else
    match extractUnknownIdent? msg with
    | some ident =>
      if ident.startsWith "AppCss." then
        " [lakeport: unknown CSS class: not defined by the global stylesheet and not a supported utility]"
      else if ident.any (· == '.') then
        let head := (ident.splitOn ".")[0]!
        match cssBindings.find? (fun b => b.name == head) with
        | some b => s!" [lakeport: {ident} is not a class of {b.path}]"
        | none => ""
      else
        ""
    | none => ""

/-- Format a raw multi-line Lean `--json` diagnostic `data` string with `diagHint` attached to line 1. -/
def applyDiagHint (msg : String) (cssBindings : Array CssBinding := #[]) : String :=
  let hint := diagHint msg cssBindings
  let lines := msg.splitOn "\n"
  match lines with
  | [] => hint
  | first :: rest =>
    let formattedRest := if rest.isEmpty then "" else "\n    " ++ "\n    ".intercalate rest
    first ++ hint ++ formattedRest
/-- Self-contained SVG lowering + negative-diagnostic fixture check (invocable by `lakeport test`). -/
def verifySvgFixtures : IO (Except String Lean.Json) := do
  let runCase (src : String) : IO LpResult :=
    lower src "SvgFixture.lp" (fun _ _ => pure (.error (.projectError "no local css"))) (some #["w-5", "h-5", "icon"]) true none "SvgFixture"

  -- 1. Default viewBox ("0 0 24 24") + path/circle/rect + expression attrs + mapped children
  let posSrc :=
    "import X\n" ++
    "def iconA (cls : ClassName) (sw : Nat) (cy : Nat) (pts : List Nat) :=\n" ++
    "  <div>\n" ++
    "    <svg class=\"w-5 h-5\" fill=\"none\" stroke=\"currentColor\" strokeWidth={sw} data-test=\"a\" --ink=\"#111\">\n" ++
    "      <path d=\"M2 12 L10 20\" fill=\"none\" stroke=\"currentColor\" strokeWidth=\"2\"/>\n" ++
    "      <circle cx=\"12\" cy={cy} r=\"8\" fill=\"#fff\" stroke=\"#000\" stroke-width=\"1.5\"/>\n" ++
    "      <rect x=\"1\" y=\"2\" width=\"20\" height={sw} rx=\"4\" fill=\"none\" stroke=\"red\" strokeWidth={sw}/>\n" ++
    "      {pts.map fun p => <circle key={p} cx={p} cy=\"4\" r=\"2\"/>}\n" ++
    "    </svg>\n" ++
    "    <svg viewBox=\"0 0 32 32\" class={cls}><path d=\"M0 0\"/></svg>\n" ++
    "  </div>\n"
  let rPos ← runCase posSrc
  if !rPos.diagnostics.isEmpty then
    let fmt := "\n".intercalate (rPos.diagnostics.toList.map Diag.format)
    return .error s!"unexpected diagnostics on valid SVG fixture:\n{fmt}"

  let wantSubstrings : Array String := #[
    "LakeportStyle.element", "ViewApi.ElementProps _ _", "content := (.svg",
    "kind := .svg", "kind := .path", "kind := .circle", "kind := .rect",
    "(.viewBox, \"0 0 24 24\")", "(.viewBox, \"0 0 32 32\")",
    "(.fill, \"none\")", "(.stroke, \"currentColor\")", "(.strokeWidth, (sw))",
    "(.d, \"M2 12 L10 20\")", "(.cx, \"12\")", "(.cy, (cy))", "(.r, \"8\")",
    "(.x, \"1\")", "(.y, \"2\")", "(.width, \"20\")", "(.height, (sw))", "(.rx, \"4\")",
    "(\"test\", LakeportStyle.ToAttr.toAttr \"a\")",
    "styleVars := LakeportStyle.attrList [(\"--ink\", LakeportStyle.ToAttr.toAttr \"#111\")]"
  ]
  for w in wantSubstrings do
    if !containsSubstr rPos.lean w then
      return .error s!"missing expected lowered fragment: {w}\nin:\n{rPos.lean}"
  if containsSubstr rPos.lean "\"data-lp-" then
    return .error "SVG dataAttrs keys must not contain the 'data-' prefix"

  -- 1b. Extended SVG (<g>, <line>, <polyline>, <polygon>, <ellipse>, <defs>, <linearGradient>, <stop>, <clipPath>), <img>, and <native-view>
  let extSrc :=
    "import X\n" ++
    "def mediaAndPlugin (url : String) (props : String) :=\n" ++
    "  <div>\n" ++
    "    <svg viewBox=\"0 0 24 24\" strokeLinecap=\"round\" stroke-linejoin=\"round\">\n" ++
    "      <defs><linearGradient id=\"g1\" x1=\"0\" y1=\"0\" x2=\"1\" y2=\"1\"><stop offset=\"0%\" stopColor=\"#fff\"/></linearGradient><clipPath id=\"c1\"><rect x=\"0\" y=\"0\" width=\"24\" height=\"24\"/></clipPath></defs>\n" ++
    "      <g opacity=\"0.8\" transform=\"translate(1,2)\" clip-path=\"url(#c1)\">\n" ++
    "        <line x1=\"2\" y1=\"2\" x2=\"22\" y2=\"22\" stroke=\"currentColor\"/>\n" ++
    "        <polyline points=\"2,12 8,6 14,12\"/>\n" ++
    "        <polygon points=\"12,2 22,20 2,20\" fill=\"url(#g1)\" fillRule=\"evenodd\"/>\n" ++
    "        <ellipse cx=\"12\" cy=\"12\" rx=\"6\" ry=\"4\"/>\n" ++
    "      </g>\n" ++
    "    </svg>\n" ++
    "    <img src={url} alt=\"Avatar\" fit=\"contain\" width=\"48\" height=\"48\" loading=\"lazy\"/>\n" ++
    "    <native-view view=\"@lakeport/on-device-ai/IntelligenceBadge\" props={props}><span>Fallback</span></native-view>\n" ++
    "  </div>\n"
  let rExt ← runCase extSrc
  if !rExt.diagnostics.isEmpty then
    let fmt := "\n".intercalate (rExt.diagnostics.toList.map Diag.format)
    return .error s!"unexpected diagnostics on extended SVG/img/native-view fixture:\n{fmt}"
  let extWant : Array String := #[
    "(.strokeLinecap, \"round\")", "kind := .group", "kind := .line", "kind := .polyline",
    "kind := .polygon", "kind := .ellipse", "kind := .linearGradient", "kind := .stop",
    "content := (.image", "src := (url)", "fit := .contain",
    "content := (.nativeView", "viewType := \"@lakeport/on-device-ai/IntelligenceBadge\"", "properties := (props)"
  ]
  for w in extWant do
    if !containsSubstr rExt.lean w then
      return .error s!"missing expected extended lowered fragment: {w}\nin:\n{rExt.lean}"

  -- 2. Negative diagnostics: unknown svg child (<foreignObject>, <animate>, spliced <div>), duplicate stroke-width, shape in <div>, missing <img>/<native-view> required attrs
  let negCases : Array (String × String × String × String) := #[
    ("unknown-foreignObject", "import X\ndef f := <svg><foreignObject/></svg>\n", "tsx-svg", "unknown svg child <foreignObject>"),
    ("unknown-animate", "import X\ndef f := <svg><animate/></svg>\n", "tsx-svg", "unknown svg child <animate>"),
    ("unknown-spliced-div", "import X\ndef f (xs : List Nat) := <svg>{xs.map fun k => <div key={k}/>}</svg>\n", "tsx-svg", "unknown svg child <div>"),
    ("dup-stroke-width", "import X\ndef f := <svg strokeWidth=\"2\" stroke-width=\"2\"><path d=\"M0 0\"/></svg>\n", "tsx-svg", "sets strokeWidth twice"),
    ("bad-svg-attr", "import X\ndef f := <svg xmlns=\"http://www.w3.org/2000/svg\"><path d=\"M0 0\"/></svg>\n", "tsx-svg", "unsupported attribute xmlns on <svg>"),
    ("shape-in-div", "import X\ndef f := <div><path d=\"M0 0\"/></div>\n", "tsx-svg", "<path> must be inside <svg>, not <div>"),
    ("img-no-src", "import X\ndef f := <img alt=\"x\"/>\n", "tsx-attr", "<img> needs src="),
    ("native-view-no-view", "import X\ndef f := <native-view><span>x</span></native-view>\n", "tsx-attr", "<native-view> needs view=")
  ]
  for (cname, csrc, expectCode, expectMsg) in negCases do
    let rn ← runCase csrc
    if !rn.diagnostics.any (fun d => d.code == expectCode && containsSubstr d.message expectMsg) then
      let fmt := "\n".intercalate (rn.diagnostics.toList.map Diag.format)
      return .error s!"negative case '{cname}' expected {expectCode} '{expectMsg}', got:\n{fmt}"

  return .ok (Lean.Json.mkObj [
    ("positive_fragments_checked", .num (wantSubstrings.size + extWant.size)),
    ("negative_cases_checked", .num negCases.size),
    ("ok", .bool true)
  ])

/-- Self-contained lowering + negative-diagnostic check for form controls, links, semantic HTML,
    fragments, dialog, and 6-target A11y attributes. -/
def verifyElementsA11yFixtures : IO (Except String Lean.Json) := do
  let runCase (src : String) : IO LpResult :=
    lower src "ElementsA11yFixture.lp" (fun _ _ => pure (.error (.projectError "no local css"))) (some #["card", "btn"]) true none "ElementsA11yFixture"

  let posSrc :=
    "import X\n" ++
    "def fullView (email : String) (ok : Bool) (roleVal : String) (go : A) (onSub : A) (onCls : A) (onChg : String → A) (f : F) :=\n" ++
    "  <>\n" ++
    "    <article className=\"card\" id=\"profile-card\" role=\"region\" aria-label=\"Profile\" tabIndex={0} data-qa=\"card\">\n" ++
    "      <h4>Account</h4>\n" ++
    "      <h5>Details</h5>\n" ++
    "      <h6>Meta</h6>\n" ++
    "      <code>v1</code>\n" ++
    "      <pre>raw</pre>\n" ++
    "      <hr/>\n" ++
    "      <a href=\"/settings\" target=\"_blank\" rel=\"noopener\" aria-current=\"page\" onClick={go}>Settings</a>\n" ++
    "      <form noValidate valid={ok} onSubmit={onSub}>\n" ++
    "        <fieldset>\n" ++
    "          <legend>Credentials</legend>\n" ++
    "          <label htmlFor=\"email-in\">Email</label>\n" ++
    "          <input id=\"email-in\" type=\"email\" value={email} field={f} required readOnly autoComplete=\"email\" name=\"email\" form=\"f1\" aria-describedby=\"hint\" onChange={onChg}/>\n" ++
    "          <input type=\"checkbox\" aria-label=\"Agree\" checked={ok} indeterminate={false} onChange={onChg}/>\n" ++
    "          <input type=\"range\" label=\"Volume\" value=\"50\" field={f} min=\"0\" max=\"100\" step=\"5\"/>\n" ++
    "          <select value={roleVal} name=\"role\" required onChange={onChg}>\n" ++
    "            <optgroup label=\"Team\">\n" ++
    "              <option value=\"viewer\">Viewer</option>\n" ++
    "              <option value=\"editor\" selected>Editor</option>\n" ++
    "            </optgroup>\n" ++
    "          </select>\n" ++
    "        </fieldset>\n" ++
    "      </form>\n" ++
    "      <ul><li>One</li></ul>\n" ++
    "      <ol><li>First</li></ol>\n" ++
    "      <table><thead><tr><th>K</th></tr></thead><tbody><tr><td>V</td></tr></tbody><tfoot><tr><td>End</td></tr></tfoot></table>\n" ++
    "      <dialog open modal aria-modal=\"true\" aria-live=\"polite\" aria-expanded={ok} aria-checked=\"mixed\" aria-pressed=\"true\" aria-controls=\"panel-1\" onClose={onCls}>Hi</dialog>\n" ++
    "    </article>\n" ++
    "  </>\n"
  let rPos ← runCase posSrc
  if !rPos.diagnostics.isEmpty then
    let fmt := "\n".intercalate (rPos.diagnostics.toList.map Diag.format)
    return .error s!"unexpected diagnostics on valid elements/a11y fixture:\n{fmt}"

  let wantSubstrings : Array String := #[
    "LakeportStyle.fragment",
    "content := (.container ViewApi.ContainerTag.article)",
    "content := (.container ViewApi.ContainerTag.h4)",
    "content := (.container ViewApi.ContainerTag.code)",
    "content := (.container ViewApi.ContainerTag.pre)",
    "content := .hr",
    "content := (.link { href := \"/settings\", target := .blank, rel := some \"noopener\" })",
    "content := (.form { noValidate := true, valid := LakeportStyle.ToOptBool.toOptBool (ok) })",
    "content := (.container ViewApi.ContainerTag.fieldset)",
    "content := (.container ViewApi.ContainerTag.legend)",
    "content := (.label { htmlFor := some \"email-in\" })",
    "inputType := .email",
    "inputType := .checkbox",
    "inputType := .range",
    "content := (.select",
    "content := (.optgroup",
    "content := (.option",
    "content := (.container ViewApi.ContainerTag.ul)",
    "content := (.container ViewApi.ContainerTag.table)",
    "content := (.dialog { isOpen := true, modal := true })",
    "role := some .region",
    "ariaCurrent := some .page",
    "ariaLive := some .polite",
    "ariaChecked := some .mixed",
    "ariaPressed := some .true",
    "ariaControls := some \"panel-1\"",
    "⟨.change,",
    "⟨.submit,",
    "⟨.close,"
  ]
  for w in wantSubstrings do
    if !containsSubstr rPos.lean w then
      return .error s!"missing expected lowered fragment: {w}\nin:\n{rPos.lean}"

  let negCases : Array (String × String × String × String) := #[
    ("bad-input-type", "import X\ndef f (x : String) (fld : F) := <input type=\"bogus\" value={x} field={fld}/>\n", "tsx-attr", "unsupported input type"),
    ("bad-link-target", "import X\ndef f := <a href=\"/x\" target=\"_weird\">x</a>\n", "tsx-attr", "unsupported <a> target"),
    ("bad-aria-role", "import X\ndef f := <div role=\"notarole\"/>\n", "tsx-attr", "unsupported ARIA role"),
    ("dup-aria-label", "import X\ndef f := <div aria-label=\"a\" ariaLabel=\"b\"/>\n", "tsx-attr", "sets both aria-label and ariaLabel")
  ]
  for (cname, csrc, expectCode, expectMsg) in negCases do
    let rn ← runCase csrc
    if !rn.diagnostics.any (fun d => d.code == expectCode && containsSubstr d.message expectMsg) then
      let fmt := "\n".intercalate (rn.diagnostics.toList.map Diag.format)
      return .error s!"negative case '{cname}' expected {expectCode} '{expectMsg}', got:\n{fmt}"

  return .ok (Lean.Json.mkObj [
    ("positive_fragments_checked", .num wantSubstrings.size),
    ("negative_cases_checked", .num negCases.size),
    ("ok", .bool true)
  ])

/-- Canonical JSON grammar schema exported for `lakeport-lsp` and external tooling so no second copy
    of the tag/attribute/event tables can ever drift from `LakeportCli.LpTsx`. -/
def validInputTypes : Array String := #[
  "text", "password", "email", "number", "search", "tel", "url", "date", "checkbox", "radio", "range", "file"
]

def validLinkTargets : Array String := #["_self", "_blank", "_parent", "_top"]

def validAriaRoles : Array String := #[
  "banner", "complementary", "contentinfo", "form", "main", "navigation", "region", "search",
  "alert", "alertdialog", "button", "checkbox", "combobox", "dialog", "gridcell", "link",
  "listbox", "menu", "menubar", "menuitem", "menuitemcheckbox", "menuitemradio", "option",
  "progressbar", "radio", "radiogroup", "scrollbar", "searchbox", "separator", "slider",
  "spinbutton", "status", "switch", "tab", "tablist", "tabpanel", "textbox", "timer",
  "tooltip", "tree", "treegrid", "treeitem", "article", "cell", "columnheader", "definition",
  "directory", "document", "feed", "figure", "group", "heading", "img", "list", "listitem",
  "math", "none", "note", "presentation", "row", "rowgroup", "rowheader", "table", "term",
  "toolbar", "log", "marquee"
]

def validAriaTriState : Array String := #["true", "false", "mixed"]
def validAriaLive : Array String := #["off", "polite", "assertive"]
def validAriaCurrent : Array String := #["false", "true", "page", "step", "location", "date", "time"]

def dumpTsxSchemaJson : Lean.Json :=
  let arrStr (xs : Array String) : Lean.Json := .arr (xs.map .str)
  let arrPairs (xs : Array (String × String)) : Lean.Json :=
    .arr (xs.map fun (a, b) => .arr #[.str a, .str b])
  let shapeAttrEntries := svgChildTags.toList.map fun t => (t, arrPairs (svgShapeAttrMap t))
  let shapeReqEntries := svgChildTags.toList.map fun t => (t, arrStr (svgShapeRequired t))
  Lean.Json.mkObj [
    ("schemaVersion", .num 1),
    ("source", .str "packages/lakeport-cli/src/LakeportCli/LpTsx.lean"),
    ("containerTags", arrStr containerTags),
    ("tags", arrStr tags),
    ("specialTags", arrStr #["img", "native-view", "svg"]),
    ("leafTags", arrStr (#["img", "input", "textarea", "hr"] ++ svgShapeTags)),
    ("elementEventAttrs", arrPairs elementEventAttrs),
    ("a11yAttrs", arrStr a11yAttrs),
    ("commonAttrs", arrStr commonAttrs),
    ("keywordExprPrev", arrStr keywordExprPrev),
    ("tagAttrs", Lean.Json.mkObj [
      ("button", arrStr buttonAttrs),
      ("input", arrStr inputAttrs),
      ("textarea", arrStr inputAttrs),
      ("a", arrStr linkAttrs),
      ("select", arrStr selectAttrs),
      ("option", arrStr optionAttrs),
      ("optgroup", arrStr optgroupAttrs),
      ("label", arrStr labelAttrs),
      ("form", arrStr formAttrs),
      ("dialog", arrStr dialogAttrs),
      ("img", arrStr imgAttrs),
      ("native-view", arrStr nativeViewAttrs)
    ]),
    ("svg", Lean.Json.mkObj [
      ("defaultViewBox", .str svgDefaultViewBox),
      ("shapeTags", arrStr svgShapeTags),
      ("containerTags", arrStr svgContainerTags),
      ("childTags", arrStr svgChildTags),
      ("rootAttrMap", arrPairs svgRootAttrMap),
      ("shapeAttrMap", Lean.Json.mkObj shapeAttrEntries),
      ("shapeRequired", Lean.Json.mkObj shapeReqEntries)
    ]),
    ("enums", Lean.Json.mkObj [
      ("inputTypes", arrStr validInputTypes),
      ("linkTargets", arrStr validLinkTargets),
      ("ariaRoles", arrStr validAriaRoles),
      ("ariaTriState", arrStr validAriaTriState),
      ("ariaLive", arrStr validAriaLive),
      ("ariaCurrent", arrStr validAriaCurrent),
      ("imgFit", arrStr #["contain", "cover", "fill", "none", "scale-down"]),
      ("imgLoading", arrStr #["eager", "lazy"]),
      ("imgDecoding", arrStr #["auto", "sync", "async"])
    ])
  ]

end LakeportCli.LpTsx

