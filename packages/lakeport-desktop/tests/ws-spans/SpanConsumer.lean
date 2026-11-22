import LakeportEffects.Codec
open LakeportEffects
namespace SpanConsumer

def fixture : String := "\uFEFFA\u0000|\\B🙂"
def closeFixture : String := "A\u0000B"

theorem fixture_bytes : fixture.toUTF8.data.toList =
    [(239 : UInt8),187,191,65,0,124,92,66,240,159,153,130] := by decide

def accepts (expected : EffectResp) (bytes : Lakeport.DataCodec.Bytes) : Bool :=
  match decodeEffectRespBytes bytes with
  | .ok response => decide (response = expected)
  | .error _ => false

theorem accepts_sound (expected : EffectResp) (bytes : Lakeport.DataCodec.Bytes)
    (h : accepts expected bytes = true) : decodeEffectRespBytes bytes = .ok expected := by
  unfold accepts at h
  generalize hr : decodeEffectRespBytes bytes = result at h
  cases result with
  | error _ => contradiction
  | ok response =>
    have heq : response = expected := of_decide_eq_true h
    exact congrArg Except.ok heq

private def emit (path : System.FilePath) (request : EffectReq) : IO Unit := do
  let .ok bytes := encodeEffectReqBytes request | throw (IO.userError "frontend encode rejected")
  IO.FS.writeBinFile path (Lakeport.DataCodec.toArray bytes)

private def verify (path : System.FilePath) (expected : EffectResp) : IO Unit := do
  let raw ← IO.FS.readBinFile path
  unless accepts expected (Lakeport.DataCodec.toList raw) do
    throw (IO.userError "native response did not contain the exact expected UTF8 span")

end SpanConsumer

def main (args : List String) : IO Unit := do
  match args with
  | ["emit", dir, url] =>
    IO.FS.createDirAll dir
    SpanConsumer.emit (System.FilePath.mk dir / "connect.req") (.wsConnect 1 url "")
    SpanConsumer.emit (System.FilePath.mk dir / "send.req") (.wsSend 2 1 SpanConsumer.fixture)
    SpanConsumer.emit (System.FilePath.mk dir / "close.req") (.wsClose 3 1 SpanConsumer.closeFixture)
    IO.println "compiled Lean emitted typed connect/send/close requests"
  | ["verify", dir] =>
    SpanConsumer.verify (System.FilePath.mk dir / "message.resp") (.wsMessage 1 0 SpanConsumer.fixture)
    SpanConsumer.verify (System.FilePath.mk dir / "close.resp") (.wsClosed 1 1000 SpanConsumer.closeFixture)
    IO.println "PASS compiled Lean decoded exact native NUL/BOM/message and close spans"
  | _ => throw (IO.userError "usage: emit <taskdir> <url> | verify <taskdir>")

#print axioms SpanConsumer.fixture_bytes
#print axioms SpanConsumer.accepts_sound
