import LakeportXml.Monoid
import LakeportXml.Parser
/-!
# `LakeportXml.Stream` — Non-Blocking Incremental `XmlStream` for Chunked HTTP/SSE/RSS/XMPP

Pure Lean 4 `Init` only (`0 sorry`, `0 axiom`, `0 unsafe`, `0 partial`, `0 Float`).

Advances `XmlLexState` monotonically as arbitrary byte chunks arrive (`pushBytes` / `push`),
**never re-scanning previous bytes**, handling multi-byte UTF-8 scalars split mid-character across
chunk boundaries, and immediately yielding completed top-level child elements (`<item>`, `<entry>`,
`<message>`, etc.) as soon as their closing tag arrives.
-/
namespace LakeportXml

/-- Streaming event emitted incrementally by `XmlStream`. -/
inductive XmlStreamEvent where
  | prolog (decl : XmlProlog)
  | rootStart (name : XmlName) (attrs : Array XmlAttr)
  | element (node : XmlNode)
  | rootNode (node : XmlNode)
  | rootEnd (name : XmlName)
  deriving Repr, DecidableEq, BEq, Inhabited

private structure StreamOpenFrame where
  name : XmlName
  attrs : Array XmlAttr
  children : Array XmlNode
  globalOpenOffset : Nat
  openLine : Nat
  openCol : Nat
  deriving Repr, DecidableEq, BEq, Inhabited

/-- Non-blocking incremental XML 1.0 + Namespaces stream parser state. -/
structure XmlStream where
  private buf : ByteArray := ByteArray.emptyWithCapacity 256
  private baseOffset : Nat := 0
  private baseLine : Nat := 1
  private baseCol : Nat := 1
  private tokStart : Nat := 0
  private scanPos : Nat := 0
  private lexState : XmlLexState := .content
  private bomResolved : Bool := false
  private canAcceptXmlDecl : Bool := true
  private retainRootChildren : Bool := true
  private prolog? : Option XmlProlog := none
  private stack : Array StreamOpenFrame := #[]
  private completedRoot? : Option XmlNode := none
  private pendingEvents : Array XmlStreamEvent := #[]
  deriving DecidableEq, BEq, Inhabited

instance : Repr XmlStream where
  reprPrec s _ :=
    s!"XmlStream(buffered := {s.buf.size - s.tokStart}, depth := {s.stack.size}, baseOffset := {s.baseOffset})"

namespace XmlStream

/-- Empty incremental `XmlStream` (yields top-level child elements on `push`/`pushBytes` and full `XmlDocument` on `finish`). -/
def empty : XmlStream := {}

/-- Constant-memory unbounded `XmlStream` for infinite XMPP/SSE/RSS feeds (drops emitted child elements from root retention). -/
def unbounded : XmlStream := { retainRootChildren := false }

private def advanceLineColLoop : Nat → ByteArray → Nat → Nat → Nat → Nat → Nat × Nat
  | 0, _, _, _, line, col => (line, col)
  | fuel + 1, b, limit, i, line, col =>
    if i < limit then
      if hb : i < b.size then
        let c := b[i]
        if c == 0x0A then advanceLineColLoop fuel b limit (i + 1) (line + 1) 1
        else if c == 0x0D then
          if i + 1 < b.size && (byteAt b (i + 1)) == 0x0A then advanceLineColLoop fuel b limit (i + 1) line col
          else advanceLineColLoop fuel b limit (i + 1) (line + 1) 1
        else if (c &&& 0xC0) != 0x80 then advanceLineColLoop fuel b limit (i + 1) line (col + 1)
        else advanceLineColLoop fuel b limit (i + 1) line col
      else (line, col)
    else (line, col)

private def advanceLineCol (b : ByteArray) (start stop : Nat) (line0 col0 : Nat) : Nat × Nat :=
  let limit := if stop ≤ b.size then stop else b.size
  if start ≥ limit then (line0, col0)
  else advanceLineColLoop (limit - start) b limit start line0 col0

private def streamErrAt (s : XmlStream) (localOff : Nat) (kind : XmlErrorKind) (msg : String) : XmlError :=
  let clamped := if localOff ≤ s.buf.size then localOff else s.buf.size
  let (ln, cl) := advanceLineCol s.buf 0 clamped s.baseLine s.baseCol
  { kind, message := msg, offset := s.baseOffset + localOff, line := ln, column := cl }

private def rebaseError (s : XmlStream) (e : XmlError) : XmlError :=
  streamErrAt s e.offset e.kind e.message

private def validateTokenSlice (s : XmlStream) (start stop : Nat) : Except XmlError Unit := do
  match Swar.validateUtf8RangeSwar s.buf start stop with
  | some bad => throw (streamErrAt s bad .invalidUtf8 "invalid UTF-8 or NUL byte sequence")
  | none => pure ()
  match Parser.checkLegalXmlControlBytes s.buf start stop with
  | some bad => throw (streamErrAt s bad .invalidSyntax "illegal C0 control character in XML 1.0 input")
  | none => pure ()

private def compactIfIdle (s : XmlStream) : XmlStream :=
  if s.tokStart == s.scanPos && s.tokStart ≥ 4096 then
    let (ln, cl) := advanceLineCol s.buf 0 s.tokStart s.baseLine s.baseCol
    let rem := s.buf.extract s.tokStart s.buf.size
    { s with
      buf := rem
      baseOffset := s.baseOffset + s.tokStart
      baseLine := ln
      baseCol := cl
      tokStart := 0
      scanPos := 0 }
  else
    s

private def flushTextBeforeLt (s : XmlStream) (ltPos : Nat) : Except XmlError XmlStream := do
  if ltPos ≤ s.tokStart then
    return s
  validateTokenSlice s s.tokStart ltPos
  if s.stack.isEmpty then
    let afterSp := Parser.skipSpace s.buf s.tokStart ltPos
    if afterSp < ltPos then
      throw (streamErrAt s afterSp .trailingContent "unexpected character data outside root element")
    return { s with canAcceptXmlDecl := false, tokStart := ltPos }
  else
    match Parser.unescapeSlice s.buf s.tokStart ltPos with
    | .error e => throw (rebaseError s e)
    | .ok txt =>
      let node := XmlNode.text txt
      let topIdx := s.stack.size - 1
      let top := (s.stack.getD (topIdx) default)
      let stack' :=
        if topIdx == 0 && !s.retainRootChildren then s.stack
        else s.stack.setIfInBounds topIdx { top with children := top.children.push node }
      let evs := if topIdx == 0 then s.pendingEvents.push (.rootNode node) else s.pendingEvents
      return { s with canAcceptXmlDecl := false, tokStart := ltPos, stack := stack', pendingEvents := evs }

private def commitMarkupToken (s : XmlStream) (endPos : Nat) (emitted : Array XmlNode) :
    Except XmlError (XmlStream × Array XmlNode) := do
  let pos := s.tokStart
  validateTokenSlice s pos endPos
  let b := s.buf
  if pos + 1 ≥ endPos then
    throw (streamErrAt s pos .invalidSyntax "malformed '<>' markup")
  let c1 := (byteAt b (pos + 1))
  if c1 == 0x3F then -- '<?...?>'
    if s.canAcceptXmlDecl && s.prolog?.isNone && s.stack.isEmpty && s.completedRoot?.isNone &&
        Parser.isXmlDeclAt b pos endPos then
      match Parser.parseXmlDecl b pos endPos with
      | .error e => throw (rebaseError s e)
      | .ok (decl, next) =>
        if next != endPos then
          throw (streamErrAt s pos .invalidProlog "malformed XML declaration boundary")
        let s' := { s with
          prolog? := some decl
          canAcceptXmlDecl := false
          tokStart := endPos
          scanPos := endPos
          lexState := .content
          pendingEvents := s.pendingEvents.push (.prolog decl) }
        return (s', emitted)
    else
      match Parser.skipPi b pos endPos with
      | .error e => throw (rebaseError s e)
      | .ok next =>
        if next != endPos then
          throw (streamErrAt s pos .invalidSyntax "malformed processing instruction")
        let s' := { s with
          canAcceptXmlDecl := false
          tokStart := endPos
          scanPos := endPos
          lexState := .content }
        return (s', emitted)
  else if c1 == 0x21 then -- '<!...'
    match Parser.parseBangConstruct b pos endPos with
    | .error e => throw (rebaseError s e)
    | .ok (.comment cs ce next) =>
      if next != endPos then
        throw (streamErrAt s pos .invalidComment "malformed XML comment")
      if s.stack.isEmpty then
        let s' := { s with
          canAcceptXmlDecl := false
          tokStart := endPos
          scanPos := endPos
          lexState := .content }
        return (s', emitted)
      else
        let node := XmlNode.comment (utf8ToString (b.extract cs ce))
        let topIdx := s.stack.size - 1
        let top := (s.stack.getD (topIdx) default)
        let stack' :=
          if topIdx == 0 && !s.retainRootChildren then s.stack
          else s.stack.setIfInBounds topIdx { top with children := top.children.push node }
        let evs := if topIdx == 0 then s.pendingEvents.push (.rootNode node) else s.pendingEvents
        let s' := { s with
          canAcceptXmlDecl := false
          tokStart := endPos
          scanPos := endPos
          lexState := .content
          stack := stack'
          pendingEvents := evs }
        return (s', emitted)
    | .ok (.cdata cs ce next) =>
      if next != endPos then
        throw (streamErrAt s pos .invalidCdata "malformed CDATA section")
      if s.stack.isEmpty then
        throw (streamErrAt s pos .invalidCdata "'<![CDATA[...]]>' is only allowed inside an element")
      let node := XmlNode.cdata (utf8ToString (b.extract cs ce))
      let topIdx := s.stack.size - 1
      let top := (s.stack.getD (topIdx) default)
      let stack' :=
        if topIdx == 0 && !s.retainRootChildren then s.stack
        else s.stack.setIfInBounds topIdx { top with children := top.children.push node }
      let evs := if topIdx == 0 then s.pendingEvents.push (.rootNode node) else s.pendingEvents
      let s' := { s with
        canAcceptXmlDecl := false
        tokStart := endPos
        scanPos := endPos
        lexState := .content
        stack := stack'
        pendingEvents := evs }
      return (s', emitted)
  else if c1 == 0x2F then -- '</tag>'
    match Parser.parseCloseTag b pos endPos with
    | .error e => throw (rebaseError s e)
    | .ok (closeName, next) =>
      if next != endPos then
        throw (streamErrAt s pos .invalidSyntax "trailing bytes inside closing tag")
      if s.stack.isEmpty then
        throw (streamErrAt s pos .mismatchedCloseTag "unexpected closing tag outside root element")
      let topIdx := s.stack.size - 1
      let top := (s.stack.getD (topIdx) default)
      if top.name != closeName then
        throw (streamErrAt s pos .mismatchedCloseTag
          s!"mismatched closing tag '</{closeName.qname}>' for '<{top.name.qname}>'")
      let completed := XmlNode.element top.name top.attrs top.children
      let popped := s.stack.pop
      if popped.isEmpty then
        let s' := { s with
          canAcceptXmlDecl := false
          tokStart := endPos
          scanPos := endPos
          lexState := .content
          stack := popped
          completedRoot? := some completed
          pendingEvents := s.pendingEvents.push (.rootEnd top.name) }
        return (s', emitted)
      else if popped.size == 1 then
        let rootFrame := (popped.getD (0) default)
        let popped' :=
          if s.retainRootChildren then
            popped.setIfInBounds 0 { rootFrame with children := rootFrame.children.push completed }
          else
            popped
        let s' := { s with
          canAcceptXmlDecl := false
          tokStart := endPos
          scanPos := endPos
          lexState := .content
          stack := popped'
          pendingEvents := s.pendingEvents.push (.element completed) }
        return (s', emitted.push completed)
      else
        let pIdx := popped.size - 1
        let parent := (popped.getD (pIdx) default)
        let popped' := popped.setIfInBounds pIdx { parent with children := parent.children.push completed }
        let s' := { s with
          canAcceptXmlDecl := false
          tokStart := endPos
          scanPos := endPos
          lexState := .content
          stack := popped' }
        return (s', emitted)
  else -- '<tag ...>' or '<tag .../>'
    if s.stack.isEmpty && s.completedRoot?.isSome then
      throw (streamErrAt s pos .multipleRoots "multiple root elements are forbidden")
    match Parser.parseOpenOrSelfTag b pos endPos with
    | .error e => throw (rebaseError s e)
    | .ok (elemName, attrs, selfClose, next) =>
      if next != endPos then
        throw (streamErrAt s pos .invalidSyntax "malformed opening tag")
      if selfClose then
        let node := XmlNode.element elemName attrs #[]
        if s.stack.isEmpty then
          let evs := (s.pendingEvents.push (.rootStart elemName attrs)).push (.rootEnd elemName)
          let s' := { s with
            canAcceptXmlDecl := false
            tokStart := endPos
            scanPos := endPos
            lexState := .content
            completedRoot? := some node
            pendingEvents := evs }
          return (s', emitted)
        else if s.stack.size == 1 then
          let rootFrame := (s.stack.getD (0) default)
          let stack' :=
            if s.retainRootChildren then
              s.stack.setIfInBounds 0 { rootFrame with children := rootFrame.children.push node }
            else
              s.stack
          let s' := { s with
            canAcceptXmlDecl := false
            tokStart := endPos
            scanPos := endPos
            lexState := .content
            stack := stack'
            pendingEvents := s.pendingEvents.push (.element node) }
          return (s', emitted.push node)
        else
          let pIdx := s.stack.size - 1
          let parent := (s.stack.getD (pIdx) default)
          let stack' := s.stack.setIfInBounds pIdx { parent with children := parent.children.push node }
          let s' := { s with
            canAcceptXmlDecl := false
            tokStart := endPos
            scanPos := endPos
            lexState := .content
            stack := stack' }
          return (s', emitted)
      else
        let (ln, cl) := advanceLineCol b 0 pos s.baseLine s.baseCol
        let frame : StreamOpenFrame := {
          name := elemName
          attrs
          children := #[]
          globalOpenOffset := s.baseOffset + pos
          openLine := ln
          openCol := cl
        }
        let evs := if s.stack.isEmpty then s.pendingEvents.push (.rootStart elemName attrs) else s.pendingEvents
        let s' := { s with
          canAcceptXmlDecl := false
          tokStart := endPos
          scanPos := endPos
          lexState := .content
          stack := s.stack.push frame
          pendingEvents := evs }
        return (s', emitted)

private def scanStreamLoop : Nat → Nat → XmlStream → Array XmlNode →
    Except XmlError (XmlStream × Array XmlNode)
  | 0, _, s, emitted => .ok (s, emitted)
  | fuel + 1, stop, s, emitted =>
    if s.scanPos < stop then
      match s.lexState with
      | .content =>
        let hit := Swar.scanByteSwar s.buf s.scanPos stop 0x3C -- '<'
        if hit < stop then do
          let s1 ← flushTextBeforeLt s hit
          let s2 := { s1 with tokStart := hit, scanPos := hit + 1, lexState := .ltSeen }
          scanStreamLoop fuel stop s2 emitted
        else
          .ok ({ s with scanPos := stop }, emitted)
      | .decl =>
        let k :=
          if s.tokStart + 2 < stop && (byteAt s.buf (s.tokStart + 2)) == 0x2D then XmlErrorKind.invalidComment
          else if s.tokStart + 2 < stop && (byteAt s.buf (s.tokStart + 2)) == 0x5B then XmlErrorKind.invalidCdata
          else XmlErrorKind.forbiddenDtd
        .error (streamErrAt s s.tokStart k
          "DTD / DOCTYPE / ENTITY or malformed '<!' markup is forbidden")
      | .attrDQ =>
        let hit := Swar.scanByteSwar s.buf s.scanPos stop 0x22
        if hit < stop then
          scanStreamLoop fuel stop { s with scanPos := hit + 1, lexState := .inTag } emitted
        else
          .ok ({ s with scanPos := stop }, emitted)
      | .attrSQ =>
        let hit := Swar.scanByteSwar s.buf s.scanPos stop 0x27
        if hit < stop then
          scanStreamLoop fuel stop { s with scanPos := hit + 1, lexState := .inTag } emitted
        else
          .ok ({ s with scanPos := stop }, emitted)
      | .pi =>
        let hit := Swar.scanByteSwar s.buf s.scanPos stop 0x3F
        if hit < stop then
          scanStreamLoop fuel stop { s with scanPos := hit + 1, lexState := .piQ } emitted
        else
          .ok ({ s with scanPos := stop }, emitted)
      | .comment =>
        let hit := Swar.scanByteSwar s.buf s.scanPos stop 0x2D
        if hit < stop then
          scanStreamLoop fuel stop { s with scanPos := hit + 1, lexState := .commentDash1 } emitted
        else
          .ok ({ s with scanPos := stop }, emitted)
      | .cdata =>
        let hit := Swar.scanByteSwar s.buf s.scanPos stop 0x5D
        if hit < stop then
          scanStreamLoop fuel stop { s with scanPos := hit + 1, lexState := .cdataBracket1 } emitted
        else
          .ok ({ s with scanPos := stop }, emitted)
      | st =>
        let c := (byteAt s.buf (s.scanPos))
        let nextSt := xmlLexStep st c
        let nextPos := s.scanPos + 1
        if nextSt == .decl then
          let k :=
            if s.tokStart + 2 < stop && (byteAt s.buf (s.tokStart + 2)) == 0x2D then XmlErrorKind.invalidComment
            else if s.tokStart + 2 < stop && (byteAt s.buf (s.tokStart + 2)) == 0x5B then XmlErrorKind.invalidCdata
            else XmlErrorKind.forbiddenDtd
          .error (streamErrAt s s.tokStart k
            "DTD / DOCTYPE / ENTITY declarations are strictly forbidden (XXE & Billion Laughs protection)")
        else if nextSt == .content then do
          let (s', em') ← commitMarkupToken { s with scanPos := nextPos } nextPos emitted
          scanStreamLoop fuel stop s' em'
        else
          scanStreamLoop fuel stop { s with scanPos := nextPos, lexState := nextSt } emitted
    else
      .ok (s, emitted)

/--
Feed a raw `ByteArray` chunk into `XmlStream` without blocking or re-scanning previous bytes.
Returns `(updatedStream, newlyCompletedTopLevelChildElements)`.
-/
def pushBytes (s0 : XmlStream) (chunk : ByteArray) : Except XmlError (XmlStream × Array XmlNode) := do
  if chunk.size == 0 && s0.scanPos ≥ s0.buf.size then
    return (s0, #[])
  let s1 :=
    if chunk.size == 0 then s0
    else { s0 with buf := Serializer.appendBytes s0.buf chunk }
  -- Resolve optional 3-byte UTF-8 BOM at offset 0 once enough bytes arrive
  if !s1.bomResolved then
    if s1.buf.size ≥ 1 && (byteAt s1.buf (0)) != 0xEF then
      let s2 := { s1 with bomResolved := true }
      let stop := s2.buf.size
      let (s3, emitted) ← scanStreamLoop (stop - s2.scanPos + 1) stop s2 #[]
      return (compactIfIdle s3, emitted)
    else if s1.buf.size ≥ 3 then
      let s2 :=
        if (byteAt s1.buf (0)) == 0xEF && (byteAt s1.buf (1)) == 0xBB && (byteAt s1.buf (2)) == 0xBF then
          { s1 with bomResolved := true, tokStart := 3, scanPos := 3 }
        else
          { s1 with bomResolved := true }
      let stop := s2.buf.size
      let (s3, emitted) ← scanStreamLoop (stop - s2.scanPos + 1) stop s2 #[]
      return (compactIfIdle s3, emitted)
    else
      return (s1, #[])
  else
    let stop := s1.buf.size
    let (s2, emitted) ← scanStreamLoop (stop - s1.scanPos + 1) stop s1 #[]
    return (compactIfIdle s2, emitted)

/-- Feed a UTF-8 `String` chunk into `XmlStream`. -/
@[inline] def push (s : XmlStream) (chunk : String) : Except XmlError (XmlStream × Array XmlNode) :=
  s.pushBytes chunk.toUTF8

/-- Drain accumulated low-level `XmlStreamEvent`s since the last call. -/
def takeEvents (s : XmlStream) : XmlStream × Array XmlStreamEvent :=
  ({ s with pendingEvents := #[] }, s.pendingEvents)

/--
Finalize stream at EOF: verifies no unclosed tags, comments, CDATA, PIs, or trailing non-whitespace,
and returns the completed `XmlDocument`.
-/
def finish (s0 : XmlStream) : Except XmlError XmlDocument := do
  let s ←
    if !s0.bomResolved && s0.buf.size > 0 then do
      let (s', _) ← pushBytes { s0 with bomResolved := true } ByteArray.empty
      pure s'
    else
      pure s0
  let stop := s.buf.size
  if s.lexState != .content then
    validateTokenSlice s s.tokStart stop
    throw (streamErrAt s s.tokStart .unexpectedEof "unexpected end of XML stream inside unclosed markup")
  if s.scanPos > s.tokStart then
    validateTokenSlice s s.tokStart s.scanPos
    let afterSp := Parser.skipSpace s.buf s.tokStart s.scanPos
    if afterSp < s.scanPos then
      throw (streamErrAt s afterSp .trailingContent "unexpected character data outside root element")
  if !s.stack.isEmpty then
    let top := (s.stack.getD (s.stack.size - 1) default)
    throw {
      kind := .unclosedTag
      message := s!"unclosed element '<{top.name.qname}>'"
      offset := top.globalOpenOffset
      line := top.openLine
      column := top.openCol
    }
  match s.completedRoot? with
  | none => throw (streamErrAt s s.scanPos .missingRoot "XML stream ended with no root element")
  | some root => return { prolog := s.prolog?, root }

end XmlStream

end LakeportXml
