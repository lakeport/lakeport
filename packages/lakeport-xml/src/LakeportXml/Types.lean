/-!
# `LakeportXml.Types` — Core XML 1.0 + Namespaces AST, Errors, Builders & Query Helpers

Pure Lean 4 `Init` only (`0 sorry`, `0 axiom`, `0 unsafe`, `0 partial`, `0 Float`).
-/
namespace LakeportXml

/-- Total, panic-free byte lookup on `ByteArray` (returns `0` when out of bounds). -/
@[inline] def byteAt (b : ByteArray) (i : Nat) : UInt8 :=
  if h : i < b.size then b[i] else 0

/-- Total, panic-free UTF-8 decoding (returns `""` on invalid UTF-8). -/
@[inline] def utf8ToString (b : ByteArray) : String :=
  (String.fromUTF8? b).getD ""

/-- XML 1.0 + Namespaces qualified name (`prefix:localName` or unprefixed `localName`). -/
structure XmlName where
  prefix? : Option String := none
  localName : String
  deriving Repr, DecidableEq, BEq, Inhabited

namespace XmlName

/-- Render the qualified name (`"prefix:localName"` or `"localName"`). -/
@[inline] def qname (n : XmlName) : String :=
  match n.prefix? with
  | none => n.localName
  | some p => p ++ ":" ++ n.localName

instance : ToString XmlName := ⟨XmlName.qname⟩

private def findColonLoop : Nat → ByteArray → Nat → Option Nat
  | 0, _, _ => none
  | fuel + 1, b, i =>
    if h : i < b.size then
      if b[i] == 0x3A then
        some i
      else
        findColonLoop fuel b (i + 1)
    else
      none

/-- Parse `"prefix:localName"` or `"localName"` into `XmlName` via `ByteArray` slice. -/
def parse (raw : String) : XmlName :=
  let b := raw.toUTF8
  match findColonLoop b.size b 0 with
  | none => { prefix? := none, localName := raw }
  | some idx =>
    let pfx := utf8ToString (b.extract 0 idx)
    let loc := utf8ToString (b.extract (idx + 1) b.size)
    { prefix? := some pfx, localName := loc }

/-- Match a query key against either `qname` or (when unprefixed) `localName`. -/
@[inline] def matchesKey (n : XmlName) (key : String) : Bool :=
  n.qname == key || (n.prefix?.isSome && n.localName == key)

end XmlName

/-- XML attribute (`name="value"`). -/
structure XmlAttr where
  name : XmlName
  value : String
  deriving Repr, DecidableEq, BEq, Inhabited

/-- XML 1.0 prolog declaration (`<?xml version="1.0" encoding="UTF-8" standalone="yes"?>`). -/
structure XmlProlog where
  version : String := "1.0"
  encoding : Option String := some "UTF-8"
  standalone : Option Bool := none
  deriving Repr, DecidableEq, BEq, Inhabited

/-- XML 1.0 + Namespaces DOM / AST node. -/
inductive XmlNode where
  | element (name : XmlName) (attrs : Array XmlAttr) (children : Array XmlNode)
  | text (content : String)
  | cdata (content : String)
  | comment (content : String)
  deriving Repr, Inhabited

mutual
/-- Total kernel-verified decidable equality on `XmlNode`. -/
def xmlNodeDecEq : (a b : XmlNode) → Decidable (a = b)
  | .element n1 a1 c1, .element n2 a2 c2 =>
    match decEq n1 n2, decEq a1 a2, xmlNodeListDecEq c1.toList c2.toList with
    | isTrue hn, isTrue ha, isTrue hc =>
      isTrue (by subst hn; subst ha; have hc' : c1 = c2 := Array.ext' hc; subst hc'; rfl)
    | isFalse hn, _, _ => isFalse (fun h => by injection h with h1 _ _; exact hn h1)
    | _, isFalse ha, _ => isFalse (fun h => by injection h with _ h2 _; exact ha h2)
    | _, _, isFalse hc => isFalse (fun h => by injection h with _ _ h3; subst h3; exact hc rfl)
  | .text s1, .text s2 =>
    match decEq s1 s2 with
    | isTrue h => isTrue (by subst h; rfl)
    | isFalse h => isFalse (fun heq => by injection heq with h1; exact h h1)
  | .cdata s1, .cdata s2 =>
    match decEq s1 s2 with
    | isTrue h => isTrue (by subst h; rfl)
    | isFalse h => isFalse (fun heq => by injection heq with h1; exact h h1)
  | .comment s1, .comment s2 =>
    match decEq s1 s2 with
    | isTrue h => isTrue (by subst h; rfl)
    | isFalse h => isFalse (fun heq => by injection heq with h1; exact h h1)
  | .element _ _ _, .text _ => isFalse (fun h => nomatch h)
  | .element _ _ _, .cdata _ => isFalse (fun h => nomatch h)
  | .element _ _ _, .comment _ => isFalse (fun h => nomatch h)
  | .text _, .element _ _ _ => isFalse (fun h => nomatch h)
  | .text _, .cdata _ => isFalse (fun h => nomatch h)
  | .text _, .comment _ => isFalse (fun h => nomatch h)
  | .cdata _, .element _ _ _ => isFalse (fun h => nomatch h)
  | .cdata _, .text _ => isFalse (fun h => nomatch h)
  | .cdata _, .comment _ => isFalse (fun h => nomatch h)
  | .comment _, .element _ _ _ => isFalse (fun h => nomatch h)
  | .comment _, .text _ => isFalse (fun h => nomatch h)
  | .comment _, .cdata _ => isFalse (fun h => nomatch h)

/-- Helper list decidable equality for `XmlNode` child arrays. -/
def xmlNodeListDecEq : (xs ys : List XmlNode) → Decidable (xs = ys)
  | [], [] => isTrue rfl
  | _ :: _, [] => isFalse (fun h => nomatch h)
  | [], _ :: _ => isFalse (fun h => nomatch h)
  | x :: xs, y :: ys =>
    match xmlNodeDecEq x y, xmlNodeListDecEq xs ys with
    | isTrue hx, isTrue hxs => isTrue (by subst hx; subst hxs; rfl)
    | isFalse hx, _ => isFalse (fun h => by injection h with h1 _; exact hx h1)
    | _, isFalse hxs => isFalse (fun h => by injection h with _ h2; exact hxs h2)
end

instance : DecidableEq XmlNode := xmlNodeDecEq
instance : BEq XmlNode := ⟨fun a b => decide (a = b)⟩

/-- Complete XML 1.0 document with optional `<?xml ...?>` prolog and root element/node. -/
structure XmlDocument where
  prolog : Option XmlProlog := none
  root : XmlNode
  deriving Repr, DecidableEq, BEq, Inhabited

/-- Structured XML error classification, including deterministic DTD/XXE rejection. -/
inductive XmlErrorKind where
  | unexpectedEof
  | invalidSyntax
  | invalidName
  | duplicateAttribute
  | mismatchedCloseTag
  | unclosedTag
  | forbiddenDtd
  | invalidEntity
  | invalidCharRef
  | invalidComment
  | invalidCdata
  | invalidProlog
  | invalidUtf8
  | trailingContent
  | missingRoot
  | multipleRoots
  | missingAttribute
  | missingChild
  | codecError
  deriving Repr, DecidableEq, BEq, Inhabited

namespace XmlErrorKind

def label : XmlErrorKind → String
  | .unexpectedEof => "unexpectedEof"
  | .invalidSyntax => "invalidSyntax"
  | .invalidName => "invalidName"
  | .duplicateAttribute => "duplicateAttribute"
  | .mismatchedCloseTag => "mismatchedCloseTag"
  | .unclosedTag => "unclosedTag"
  | .forbiddenDtd => "forbiddenDtd"
  | .invalidEntity => "invalidEntity"
  | .invalidCharRef => "invalidCharRef"
  | .invalidComment => "invalidComment"
  | .invalidCdata => "invalidCdata"
  | .invalidProlog => "invalidProlog"
  | .invalidUtf8 => "invalidUtf8"
  | .trailingContent => "trailingContent"
  | .missingRoot => "missingRoot"
  | .multipleRoots => "multipleRoots"
  | .missingAttribute => "missingAttribute"
  | .missingChild => "missingChild"
  | .codecError => "codecError"

instance : ToString XmlErrorKind := ⟨XmlErrorKind.label⟩

end XmlErrorKind

/-- XML diagnostic error with exact byte `offset` and 1-based `line` / `column`. -/
structure XmlError where
  kind : XmlErrorKind
  message : String
  offset : Nat := 0
  line : Nat := 1
  column : Nat := 1
  deriving Repr, DecidableEq, BEq, Inhabited

namespace XmlError

instance : ToString XmlError where
  toString e :=
    s!"XmlError({e.kind}) at {e.line}:{e.column} (offset {e.offset}): {e.message}"

private def lineColLoop : Nat → ByteArray → Nat → Nat → Nat → Nat → Nat × Nat
  | 0, _, _, _, line, col => (line, col)
  | fuel + 1, b, limit, i, line, col =>
    if i < limit then
      if hb : i < b.size then
        let byte := b[i]
        if byte == 0x0A then
          lineColLoop fuel b limit (i + 1) (line + 1) 1
        else if byte == 0x0D then
          if h2 : i + 1 < b.size then
            if b[i + 1] == 0x0A then
              lineColLoop fuel b limit (i + 1) line col
            else
              lineColLoop fuel b limit (i + 1) (line + 1) 1
          else
            lineColLoop fuel b limit (i + 1) (line + 1) 1
        else if (byte &&& 0xC0) != 0x80 then
          lineColLoop fuel b limit (i + 1) line (col + 1)
        else
          lineColLoop fuel b limit (i + 1) line col
      else
        (line, col)
    else
      (line, col)

/-- Construct an `XmlError` with exact 1-based `line` and `column` computed from `b[0..offset]`. -/
def atBytes (b : ByteArray) (offset : Nat) (kind : XmlErrorKind) (message : String) : XmlError :=
  let clamped := if offset ≤ b.size then offset else b.size
  let (line, col) := lineColLoop clamped b clamped 0 1 1
  { kind, message, offset, line, column := col }

/-- Construct a non-positional codec or query error. -/
@[inline] def mkSimple (kind : XmlErrorKind) (message : String) : XmlError :=
  { kind, message, offset := 0, line := 1, column := 1 }

end XmlError

/-! ## Verified Scalar String Helpers (used by `ToXmlAttr`/`FromXmlAttr` and `Codec`) -/

/-- ASCII digit `'0' .. '9'` for `d < 10`. -/
@[inline] def xmlDigitChar (d : Nat) : Char :=
  Char.ofNat (48 + d)

/-- Parse single ASCII digit `'0' .. '9'`. -/
@[inline] def xmlCharDigit? (c : Char) : Option Nat :=
  let n := c.toNat
  if 48 ≤ n ∧ n < 58 then some (n - 48) else none

/-- Canonical non-empty decimal digit list for `n : Nat`. -/
def xmlNatToDigits (n : Nat) : List Char :=
  if n < 10 then
    [xmlDigitChar n]
  else
    xmlNatToDigits (n / 10) ++ [xmlDigitChar (n % 10)]
termination_by n
decreasing_by all_goals omega

/-- Accumulate decimal digits into a `Nat`. -/
def xmlParseDigitsAcc : List Char → Nat → Option Nat
  | [], acc => some acc
  | c :: cs, acc =>
    match xmlCharDigit? c with
    | some d => xmlParseDigitsAcc cs (acc * 10 + d)
    | none => none

/-- Format `n : Nat` as canonical base-10 string. -/
def xmlFormatNat (n : Nat) : String :=
  String.ofList (xmlNatToDigits n)

/-- Parse a non-empty canonical/decimal `Nat` string. -/
def xmlParseNat? (s : String) : Option Nat :=
  match s.toList with
  | [] => none
  | cs => xmlParseDigitsAcc cs 0

/-- Format `i : Int` as canonical base-10 string. -/
def xmlFormatInt : Int → String
  | .ofNat n => xmlFormatNat n
  | .negSucc k => String.ofList ('-' :: xmlNatToDigits (k + 1))

/-- Parse base-10 `Int` string. -/
def xmlParseInt? (s : String) : Option Int :=
  match s.toList with
  | [] => none
  | '-' :: [] => none
  | '-' :: cs =>
    match xmlParseDigitsAcc cs 0 with
    | some 0 => some 0
    | some (k + 1) => some (.negSucc k)
    | none => none
  | cs =>
    match xmlParseDigitsAcc cs 0 with
    | some n => some (.ofNat n)
    | none => none

/-! ## Attribute Value Typeclasses -/

/-- Encode a scalar value into an XML attribute string. -/
class ToXmlAttr (α : Type) where
  toXmlAttr : α → String

/-- Decode a scalar value from an unescaped XML attribute string. -/
class FromXmlAttr (α : Type) where
  fromXmlAttr : String → Except XmlError α

instance : ToXmlAttr String where
  toXmlAttr s := s

instance : FromXmlAttr String where
  fromXmlAttr s := .ok s

instance : ToXmlAttr Bool where
  toXmlAttr b := if b then "true" else "false"

instance : FromXmlAttr Bool where
  fromXmlAttr
    | "true" => .ok true
    | "false" => .ok false
    | "1" => .ok true
    | "0" => .ok false
    | s => .error (XmlError.mkSimple .codecError s!"invalid Bool attribute '{s}'")

instance : ToXmlAttr Nat where
  toXmlAttr := xmlFormatNat

instance : FromXmlAttr Nat where
  fromXmlAttr s :=
    match xmlParseNat? s with
    | some n => .ok n
    | none => .error (XmlError.mkSimple .codecError s!"invalid Nat attribute '{s}'")

instance : ToXmlAttr Int where
  toXmlAttr := xmlFormatInt

instance : FromXmlAttr Int where
  fromXmlAttr s :=
    match xmlParseInt? s with
    | some i => .ok i
    | none => .error (XmlError.mkSimple .codecError s!"invalid Int attribute '{s}'")

instance : ToXmlAttr UInt8 where
  toXmlAttr u := xmlFormatNat u.toNat

instance : FromXmlAttr UInt8 where
  fromXmlAttr s :=
    match xmlParseNat? s with
    | some n =>
      if h : n < UInt8.size then .ok (UInt8.ofNatLT n h)
      else .error (XmlError.mkSimple .codecError s!"UInt8 attribute out of range '{s}'")
    | none => .error (XmlError.mkSimple .codecError s!"invalid UInt8 attribute '{s}'")

instance : ToXmlAttr UInt16 where
  toXmlAttr u := xmlFormatNat u.toNat

instance : FromXmlAttr UInt16 where
  fromXmlAttr s :=
    match xmlParseNat? s with
    | some n =>
      if h : n < UInt16.size then .ok (UInt16.ofNatLT n h)
      else .error (XmlError.mkSimple .codecError s!"UInt16 attribute out of range '{s}'")
    | none => .error (XmlError.mkSimple .codecError s!"invalid UInt16 attribute '{s}'")

instance : ToXmlAttr UInt32 where
  toXmlAttr u := xmlFormatNat u.toNat

instance : FromXmlAttr UInt32 where
  fromXmlAttr s :=
    match xmlParseNat? s with
    | some n =>
      if h : n < UInt32.size then .ok (UInt32.ofNatLT n h)
      else .error (XmlError.mkSimple .codecError s!"UInt32 attribute out of range '{s}'")
    | none => .error (XmlError.mkSimple .codecError s!"invalid UInt32 attribute '{s}'")

instance : ToXmlAttr UInt64 where
  toXmlAttr u := xmlFormatNat u.toNat

instance : FromXmlAttr UInt64 where
  fromXmlAttr s :=
    match xmlParseNat? s with
    | some n =>
      if h : n < UInt64.size then .ok (UInt64.ofNatLT n h)
      else .error (XmlError.mkSimple .codecError s!"UInt64 attribute out of range '{s}'")
    | none => .error (XmlError.mkSimple .codecError s!"invalid UInt64 attribute '{s}'")

/-! ## Ergonomic Builders under `Xml` -/

namespace Xml

/-- Build an `XmlNode.element` from qualified tag string, `(key, value)` pairs, and child nodes. -/
def el (tag : String) (attrs : Array (String × String) := #[]) (children : Array XmlNode := #[]) : XmlNode :=
  let parsedAttrs := (attrs.toList.map (fun (k, v) => ({ name := XmlName.parse k, value := v } : XmlAttr))).toArray
  .element (XmlName.parse tag) parsedAttrs children

/-- Build an `XmlNode.text` node. -/
@[inline] def txt (s : String) : XmlNode :=
  .text s

/-- Build an `XmlNode.cdata` node. -/
@[inline] def cdata (s : String) : XmlNode :=
  .cdata s

/-- Build an `XmlNode.comment` node. -/
@[inline] def comment (s : String) : XmlNode :=
  .comment s

/-- Build an `XmlDocument` from a root `XmlNode` and optional `XmlProlog`. -/
@[inline] def doc (root : XmlNode) (prolog : Option XmlProlog := none) : XmlDocument :=
  { prolog, root }

end Xml

/-! ## Ergonomic Query Helpers on `XmlNode` & `XmlDocument` -/

namespace XmlNode

/-- Qualified tag name (`"ns:tag"` or `"tag"`) if `node` is an element. -/
@[inline] def tag? : XmlNode → Option String
  | .element name _ _ => some name.qname
  | _ => none

/-- Local tag name (`"tag"`) if `node` is an element. -/
@[inline] def localName? : XmlNode → Option String
  | .element name _ _ => some name.localName
  | _ => none

/-- Namespace prefix (`"ns"`) if `node` is a prefixed element. -/
@[inline] def prefix? : XmlNode → Option String
  | .element name _ _ => name.prefix?
  | _ => none

/-- Attributes array of an element (`#[]` for non-element nodes). -/
@[inline] def attrs : XmlNode → Array XmlAttr
  | .element _ as _ => as
  | _ => #[]

private def findExactAttrLoop : Nat → Array XmlAttr → String → Nat → Option String
  | 0, _, _, _ => none
  | fuel + 1, as, key, i =>
    if h : i < as.size then
      let a := as[i]
      if a.name.qname == key then
        some a.value
      else
        findExactAttrLoop fuel as key (i + 1)
    else
      none

private def findLocalAttrLoop : Nat → Array XmlAttr → String → Nat → Option String
  | 0, _, _, _ => none
  | fuel + 1, as, key, i =>
    if h : i < as.size then
      let a := as[i]
      if a.name.localName == key then
        some a.value
      else
        findLocalAttrLoop fuel as key (i + 1)
    else
      none

/-- Look up attribute value by `qname` first, falling back to `localName`. -/
def attr? (node : XmlNode) (key : String) : Option String :=
  match node with
  | .element _ as _ =>
    match findExactAttrLoop as.size as key 0 with
    | some v => some v
    | none => findLocalAttrLoop as.size as key 0
  | _ => none

/-- Look up required attribute `key`, failing with `XmlErrorKind.missingAttribute` if absent. -/
def attr (node : XmlNode) (key : String) : Except XmlError String :=
  match node.attr? key with
  | some v => .ok v
  | none => .error (XmlError.mkSimple .missingAttribute s!"missing attribute '{key}'")

/-- Look up and decode required attribute `key` as `α`. -/
def attrAs (node : XmlNode) (α : Type) [FromXmlAttr α] (key : String) : Except XmlError α := do
  let raw ← node.attr key
  FromXmlAttr.fromXmlAttr raw

/-- Look up and decode optional attribute `key` as `Option α`. -/
def attrOpt (node : XmlNode) (α : Type) [FromXmlAttr α] (key : String) : Except XmlError (Option α) :=
  match node.attr? key with
  | none => .ok none
  | some raw => do
    let v ← FromXmlAttr.fromXmlAttr (α := α) raw
    return some v

/-- Direct child nodes of an element (`#[]` for non-element nodes). -/
@[inline] def children : XmlNode → Array XmlNode
  | .element _ _ cs => cs
  | _ => #[]

/-- Direct child elements of `node` (filtering out text, CDATA, and comment children). -/
def elements (node : XmlNode) : Array XmlNode :=
  match node with
  | .element _ _ cs =>
    Id.run do
      let mut out : Array XmlNode := #[]
      for c in cs do
        match c with
        | .element _ _ _ => out := out.push c
        | _ => pure ()
      return out
  | _ => #[]

/-- Direct child elements matching `tag` (`qname` or `localName`). -/
def childrenNamed (node : XmlNode) (tag : String) : Array XmlNode :=
  match node with
  | .element _ _ cs =>
    Id.run do
      let mut out : Array XmlNode := #[]
      for c in cs do
        match c with
        | .element n _ _ =>
          if n.matchesKey tag then
            out := out.push c
        | _ => pure ()
      return out
  | _ => #[]

private def findChildExactLoop : Nat → Array XmlNode → String → Nat → Option XmlNode
  | 0, _, _, _ => none
  | fuel + 1, cs, tag, i =>
    if h : i < cs.size then
      match cs[i] with
      | e@(.element n _ _) =>
        if n.qname == tag then some e else findChildExactLoop fuel cs tag (i + 1)
      | _ => findChildExactLoop fuel cs tag (i + 1)
    else
      none

private def findChildLocalLoop : Nat → Array XmlNode → String → Nat → Option XmlNode
  | 0, _, _, _ => none
  | fuel + 1, cs, tag, i =>
    if h : i < cs.size then
      match cs[i] with
      | e@(.element n _ _) =>
        if n.localName == tag then some e else findChildLocalLoop fuel cs tag (i + 1)
      | _ => findChildLocalLoop fuel cs tag (i + 1)
    else
      none

/-- First direct child element matching `tag` (`qname` prioritized over `localName`). -/
def child? (node : XmlNode) (tag : String) : Option XmlNode :=
  match node with
  | .element _ _ cs =>
    match findChildExactLoop cs.size cs tag 0 with
    | some c => some c
    | none => findChildLocalLoop cs.size cs tag 0
  | _ => none

/-- First direct child element matching `tag`, or `XmlErrorKind.missingChild` if absent. -/
def child (node : XmlNode) (tag : String) : Except XmlError XmlNode :=
  match node.child? tag with
  | some c => .ok c
  | none => .error (XmlError.mkSimple .missingChild s!"missing child element '{tag}'")

mutual
private def appendNodeText : XmlNode → ByteArray → ByteArray
  | .text s, buf =>
    let sb := s.toUTF8
    ByteArray.copySlice sb 0 buf buf.size sb.size false
  | .cdata s, buf =>
    let sb := s.toUTF8
    ByteArray.copySlice sb 0 buf buf.size sb.size false
  | .comment _, buf =>
    buf
  | .element _ _ cs, buf =>
    appendNodeListText cs.toList buf

private def appendNodeListText : List XmlNode → ByteArray → ByteArray
  | [], buf => buf
  | c :: cs, buf => appendNodeListText cs (appendNodeText c buf)
end

/-- Concatenate all descendant `.text` and `.cdata` contents in document order (ignoring comments). -/
def textContent (node : XmlNode) : String :=
  match node with
  | .text s => s
  | .cdata s => s
  | .comment _ => ""
  | .element _ _ _ =>
    let buf := appendNodeText node (ByteArray.emptyWithCapacity 64)
    utf8ToString buf

end XmlNode

namespace XmlDocument

@[inline] def tag? (doc : XmlDocument) : Option String := doc.root.tag?
@[inline] def localName? (doc : XmlDocument) : Option String := doc.root.localName?
@[inline] def prefix? (doc : XmlDocument) : Option String := doc.root.prefix?
@[inline] def attrs (doc : XmlDocument) : Array XmlAttr := doc.root.attrs
@[inline] def attr? (doc : XmlDocument) (key : String) : Option String := doc.root.attr? key
@[inline] def attr (doc : XmlDocument) (key : String) : Except XmlError String := doc.root.attr key
@[inline] def attrAs (doc : XmlDocument) (α : Type) [FromXmlAttr α] (key : String) : Except XmlError α :=
  doc.root.attrAs α key
@[inline] def attrOpt (doc : XmlDocument) (α : Type) [FromXmlAttr α] (key : String) : Except XmlError (Option α) :=
  doc.root.attrOpt α key
@[inline] def children (doc : XmlDocument) : Array XmlNode := doc.root.children
@[inline] def elements (doc : XmlDocument) : Array XmlNode := doc.root.elements
@[inline] def childrenNamed (doc : XmlDocument) (tag : String) : Array XmlNode := doc.root.childrenNamed tag
@[inline] def child? (doc : XmlDocument) (tag : String) : Option XmlNode := doc.root.child? tag
@[inline] def child (doc : XmlDocument) (tag : String) : Except XmlError XmlNode := doc.root.child tag
@[inline] def textContent (doc : XmlDocument) : String := doc.root.textContent

end XmlDocument

end LakeportXml
