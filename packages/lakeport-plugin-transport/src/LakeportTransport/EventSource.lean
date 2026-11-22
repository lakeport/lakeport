import LakeportTransport.Utf8
/-! EventSource parsing and reconnect decisions authored in Lean. Feed decoded
UTF-8 characters (replacement decoding is trusted host glue). This parser is
independent of legacy HTTP_STREAM's block splitting. No host integration claim. -/
namespace LakeportTransport.EventSource
structure Event where
  type : String
  data : String
  lastEventId : String
  deriving Repr, DecidableEq, Inhabited
structure Parser where
  lineRev : List Char := []
  lineBytes : Nat := 0
  dataRev : List String := []
  dataBytes : Nat := 0
  eventType : String := ""
  idBuffer : String := ""
  lastEventId : String := ""
  retryMs : Nat := 3000
  skipLf : Bool := false
  initial : Bool := true
  deriving Repr, Inhabited

private def splitFieldLoop : List Char → List Char → List Char × List Char
  | [], left => (left.reverse, [])
  | ':' :: tail, left => (left.reverse, if tail.head? = some ' ' then tail.drop 1 else tail)
  | c :: tail, left => splitFieldLoop tail (c :: left)
private def splitField (chars : List Char) : List Char × List Char := splitFieldLoop chars []

private def decimal : List Char → Option Nat
  | [] => none
  | c :: cs => if (c :: cs).all (fun c => '0' ≤ c && c ≤ '9') then
      some ((c :: cs).foldl (fun n c => n * 10 + (c.toNat - 48)) 0) else none

/-- Limits are resource policy, not an EventSource standard guarantee. Both a
line and the pending event are bounded to 1 MiB of decoded UTF-8. -/
def line (p : Parser) : Except String (Parser × Option Event) := do
  let chars := p.lineRev.reverse
  let p := { p with lineRev := [], lineBytes := 0 }
  if chars.isEmpty then
    let ev := if p.dataRev.isEmpty then none else some {
      type := if p.eventType.isEmpty then "message" else p.eventType
      data := String.intercalate "\n" p.dataRev.reverse
      lastEventId := p.idBuffer : Event }
    return ({ p with dataRev := [], dataBytes := 0, eventType := "", lastEventId := p.idBuffer }, ev)
  else if chars.head? = some ':' then return (p, none)
  else
    let (field, value) := splitField chars
    let value := String.ofList value
    match String.ofList field with
    | "data" =>
      if p.dataBytes + value.utf8ByteSize + 1 > 1048576 then throw "EVENT_LIMIT" else
        return ({ p with dataRev := value :: p.dataRev, dataBytes := p.dataBytes + value.utf8ByteSize + 1 }, none)
    | "event" => return ({ p with eventType := value }, none)
    | "id" => return (if value.toList.contains '\x00' then p else { p with idBuffer := value }, none)
    | "retry" => return (match decimal value.toList with
        | none => p
        | some n => { p with retryMs := n }, none)
    | _ => return (p, none)

def char (p : Parser) (c : Char) : Except String (Parser × Option Event) := do
  if p.initial && c = '\uFEFF' then return ({ p with initial := false }, none)
  let wasCr := p.skipLf
  let p := { p with initial := false, skipLf := false }
  if c = '\n' && wasCr then return (p, none)
  if c = '\r' || c = '\n' then
    let (p, ev) ← line p
    return ({ p with skipLf := c == '\r' }, ev)
  else
    let n := p.lineBytes + (String.singleton c).utf8ByteSize
    if n > 1048576 then throw "LINE_LIMIT" else
      return ({ p with lineRev := c :: p.lineRev, lineBytes := n }, none)

/-- A terminal failure retains all completed events and the last accepted parser
state. consumed counts accepted characters; the failing character is excluded. -/
structure FeedResult (α : Type) where
  state : α
  events : List Event := []
  failure : Option String := none
  consumed : Nat := 0
  deriving Repr

def FeedResult.toExcept (r : FeedResult α) : Except String (α × List Event) :=
  match r.failure with
  | some e => .error e
  | none => .ok (r.state, r.events)
def FeedResult.toOption (r : FeedResult α) : Option (α × List Event) := r.toExcept.toOption

def feed (p : Parser) (text : String) : FeedResult Parser := Id.run do
  let mut state := p
  let mut events := []
  let mut consumed := 0
  for c in text.toList do
    match char state c with
    | .error e => return ⟨state, events.reverse, some e, consumed⟩
    | .ok (next, ev) =>
      state := next
      consumed := consumed + 1
      if let some ev := ev then events := ev :: events
  return ⟨state, events.reverse, none, consumed⟩

/-- Decoder state is advanced only for inspected bytes. On failure the final
inspected byte is included in consumed; pendingChars records any decoded suffix
not accepted by the parser. A failed result is terminal, never resumable. -/
structure ByteParser where
  parser : Parser := {}
  decoder : Utf8.Decoder := {}
  pendingChars : List Char := []
  deriving Repr, Inhabited

def feedBytes (s : ByteParser) (bytes : ByteArray) : FeedResult ByteParser := Id.run do
  let mut state := s
  let mut events := []
  let mut consumed := 0
  for b in bytes.data do
    let (decoder, chars) := Utf8.byte state.decoder b
    consumed := consumed + 1
    state := { state with decoder := decoder, pendingChars := chars }
    for c in chars do
      match char state.parser c with
      | .error e => return ⟨state, events.reverse, some e, consumed⟩
      | .ok (parser, ev) =>
        state := { state with parser := parser, pendingChars := state.pendingChars.drop 1 }
        if let some ev := ev then events := ev :: events
  return ⟨state, events.reverse, none, consumed⟩

/-- Flush replacement decoding, then discard an unfinished line/event at EOF.
A replacement at EOF cannot itself create a dispatching blank line. -/
def finishBytes (s : ByteParser) : Except String Parser := do
  let (_, text) := Utf8.finish s.decoder
  return (← (feed s.parser text).toExcept).1

/-- EOF discards an incomplete event. Reconnect uses only dispatched ID state. -/
def reconnectParser (p : Parser) : Parser :=
  { lastEventId := p.lastEventId, idBuffer := p.lastEventId, retryMs := p.retryMs }

inductive Phase where
  | connecting | open | waiting | closed
  deriving Repr, DecidableEq, Inhabited
structure Connection where
  phase : Phase := .connecting
  parser : Parser := {}
  deriving Repr, Inhabited

def close (c : Connection) : Connection := { c with phase := .closed }
def networkFailure (c : Connection) : Connection :=
  if c.phase = .closed then c else { c with phase := .waiting, parser := reconnectParser c.parser }
def response (c : Connection) (status : Nat) (eventStreamMime : Bool) : Connection :=
  if c.phase = .closed then c
  else if status = 200 && eventStreamMime then { c with phase := .open }
  else close c

theorem closed_no_reconnect (c : Connection) : (networkFailure (close c)).phase = .closed := by
  simp [networkFailure, close]
theorem stop_204 (c : Connection) (mime : Bool) : (response c 204 mime).phase = .closed := by
  simp [response, close]; split <;> simp_all

example : (feed {} "data: hello\r\ndata: world\r\n\r\n").toOption.map Prod.snd =
    some [⟨"message", "hello\nworld", ""⟩] := by decide
example : (feed {} "\uFEFFid: 7\nevent: custom\ndata: x\n\n").toOption.map Prod.snd =
    some [⟨"custom", "x", "7"⟩] := by decide
example : (feed {} "data: unfinished").toOption.map Prod.snd = some [] := by decide
end LakeportTransport.EventSource
