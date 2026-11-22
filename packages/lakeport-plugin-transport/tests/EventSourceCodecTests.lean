import LakeportTransport.EventSource
open LakeportTransport
private def check (ok : Bool) (message : String) : IO Unit :=
  unless ok do throw (IO.userError message)
private def hexDigit (c : Char) : Option Nat :=
  if '0' ≤ c && c ≤ '9' then some (c.toNat - 48)
  else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 87) else none
private def unhex (text : String) : Option ByteArray := do
  let chars := text.toList.toArray
  if chars.size % 2 != 0 then none else do
  let mut bytes := ByteArray.empty
  for i in [:chars.size / 2] do
    let hi ← hexDigit chars[i*2]!
    let lo ← hexDigit chars[i*2+1]!
    bytes := bytes.push (UInt8.ofNat (hi*16+lo))
  return bytes
private def utf8Case (input expected : ByteArray) : IO Unit := do
  let (state, text) := Utf8.feed {} input
  check ((text ++ (Utf8.finish state).2).toUTF8 == expected) "whole UTF8 differs from independent oracle"
  let mut state : Utf8.Decoder := {}
  let mut out := ""
  for byte in input.data do
    let (next, text) := Utf8.feed state (ByteArray.mk #[byte])
    state := next; out := out ++ text
  check ((out ++ (Utf8.finish state).2).toUTF8 == expected) "bytewise UTF8 differs from independent oracle"
private def parseCuts (bytes : ByteArray) (cut : Nat) : Except String (EventSource.Parser × List EventSource.Event) := do
  let (s, first) ← (EventSource.feedBytes {} (bytes.extract 0 cut)).toExcept
  let (s, second) ← (EventSource.feedBytes s (bytes.extract cut bytes.size)).toExcept
  return (← EventSource.finishBytes s, first ++ second)
private def sseCase (bytes : ByteArray) (expected : List EventSource.Event) (id : String := "") (retry : Nat := 3000) : IO Unit := do
  for cut in [:bytes.size+1] do
    match parseCuts bytes cut with
    | .error error => throw (IO.userError error)
    | .ok (p, events) =>
      check (events == expected && p.lastEventId == id && p.retryMs == retry) s!"SSE fixed vector differs at byte cut {cut}"
private def vectors : IO Unit := do
  sseCase "data: hello\r\ndata: world\r\n\r\n".toUTF8 [⟨"message","hello\nworld",""⟩]
  sseCase "\uFEFFid: 7\nevent: custom\ndata: 😀\n\n".toUTF8 [⟨"custom","😀","7"⟩] "7"
  sseCase "data\n\n".toUTF8 [⟨"message","",""⟩]
  sseCase "data:  two\n\n".toUTF8 [⟨"message"," two",""⟩]
  sseCase ":comment\rdata: a\rid: 1\r\rdata: b\n\n".toUTF8 [⟨"message","a","1"⟩,⟨"message","b","1"⟩] "1"
  sseCase "id: abc\n\ndata:x\n\nid\n\ndata:y\n\n".toUTF8 [⟨"message","x","abc"⟩,⟨"message","y",""⟩]
  sseCase "id:a\nid:b\x00c\ndata:z\n\n".toUTF8 [⟨"message","z","a"⟩] "a"
  sseCase "retry:12\nretry:-1\nretry:1x\nretry: 13 \ndata:a\n\n".toUTF8 [⟨"message","a",""⟩] "" 12
  sseCase "data:unfinished\nid:lost\n".toUTF8 []
  sseCase "id:keep\n\nid:lost\ndata:unfinished".toUTF8 [] "keep"
  sseCase "event:custom\n\ndata:a\n\n".toUTF8 [⟨"message","a",""⟩]
  sseCase "DATA:ignored\nunknown:x\n\uFEFFdata:ignored\ndata:yes\n\n".toUTF8 [⟨"message","yes",""⟩]
  sseCase ("data:".toUTF8 ++ ByteArray.mk #[0xE0,0x80,0x41] ++ "\n\n".toUTF8) [⟨"message","\uFFFD\uFFFDA",""⟩]
  sseCase ("data:".toUTF8 ++ ByteArray.mk #[0xF0,0x9F] ++ "\n\n".toUTF8) [⟨"message","\uFFFD",""⟩]
  sseCase ("data:a\n\n".toUTF8 ++ ByteArray.mk #[0xE2]) [⟨"message","a",""⟩]
  let p := (EventSource.feed {} "id:keep\n\nid:lost\n").toOption.get! |>.1
  check ((EventSource.reconnectParser p).idBuffer == "keep") "unfinished id leaked to reconnect"
  check ((EventSource.response {} 204 true).phase == .closed) "204 did not close"
  check ((EventSource.response {} 200 false).phase == .closed) "bad MIME did not close"
  check ((EventSource.networkFailure (EventSource.close {})).phase == .closed) "explicit close reconnected"
private def largeFields : IO Unit := do
  for count in [32768,1048576] do
    let unknown := String.ofList (List.replicate count 'x')
    let text := unknown ++ "\ndata:ok\n\n"
    let .ok (_, events) := (EventSource.feed {} text).toExcept | throw (IO.userError "bounded large unknown field failed")
    check (events == [⟨"message","ok",""⟩]) "large field changed events"
  let overflow := String.ofList (List.replicate 1048577 'x')
  check ((EventSource.feed {} overflow).toOption.isNone) "line quota not enforced"
private def batchFailures : IO Unit := do
  let completed := "id:kept\ndata:ok\n\n"
  let oversized := String.ofList (List.replicate 1048577 'x')
  for suffix in [oversized, "data:" ++ String.ofList (List.replicate 1048570 'x') ++ "\ndata:more!\n"] do
    let bytes := (completed ++ suffix).toUTF8
    let whole := EventSource.feedBytes {} bytes
    check (whole.events == [⟨"message","ok","kept"⟩] && whole.failure.isSome) "failed batch lost completed completed"
    for cut in [0,1, completed.utf8ByteSize-1,completed.utf8ByteSize, bytes.size-2,bytes.size] do
      let first := EventSource.feedBytes {} (bytes.extract 0 cut)
      let second := if first.failure.isSome then first else EventSource.feedBytes first.state (bytes.extract cut bytes.size)
      let events := if first.failure.isSome then first.events else first.events ++ second.events
      check (events == whole.events && second.failure == whole.failure && reprStr second.state == reprStr whole.state) "failed batch differs by read cut"
  let bytes := (String.join (List.replicate 1000 "data:x\n\n")).toUTF8
  let result := EventSource.feedBytes {} bytes
  check (result.failure.isNone && result.events.length == 1000 && result.consumed == bytes.size) "many-event batch failed"

def main (args : List String) : IO Unit := do
  let [corpus] := args | throw (IO.userError "independent corpus required")
  let count ← IO.FS.withFile corpus .read fun file => do
    let mut count := 0
    repeat
      let raw ← file.getLine
      if raw.isEmpty then break
      -- Leading/trailing tabs encode empty values: remove only newline above.
      let parts := (raw.dropEndWhile (fun c => c == '\n' || c == '\r')).toString.splitOn "\t"
      let [input, expected] := parts | throw (IO.userError "bad oracle record")
      let some input := unhex input | throw (IO.userError "bad input hex")
      let some expected := unhex expected | throw (IO.userError "bad oracle hex")
      utf8Case input expected
      count := count + 1
    return count
  vectors
  largeFields
  batchFailures
  (← IO.getStdout).putStrLn s!"PASS {count} independent UTF8 vectors whole/bytewise;15 fixed SSE vectors at every byte cut; reconnect/204/MIME/close guards;32768/1048576-byte fields and overflow rejection"

-- Test-only native/Wasm entrypoints; no production effect/API exports.
@[export lakeport_sse_utf8_check]
def exportedUtf8 (input expected : String) : IO Unit := do
  let some input := unhex input | throw (IO.userError "bad input hex")
  let some expected := unhex expected | throw (IO.userError "bad oracle hex")
  utf8Case input expected
@[export lakeport_sse_vectors]
def exportedVectors (_ : UInt32) : IO Unit := vectors
@[export lakeport_sse_large_fields]
def exportedLargeFields (_ : UInt32) : IO Unit := largeFields
