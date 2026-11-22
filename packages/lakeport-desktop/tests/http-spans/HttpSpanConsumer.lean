import LakeportEffects.Codec
open LakeportEffects
namespace HttpSpanConsumer

def fixture : String := "\uFEFFA\u0000|\\B🙂"
theorem fixture_bytes : fixture.toUTF8.data.toList =
    [(239 : UInt8),187,191,65,0,124,92,66,240,159,153,130] := by decide

def payload : EffectResp → Option (Nat × Nat × String)
  | .httpResult id status body => some (id, status, body)
  | .httpResponse id status _ body => some (id, status, body)
  | _ => none

def accepts (id status : Nat) (body : String) (bytes : Lakeport.DataCodec.Bytes) : Bool :=
  match decodeEffectRespBytes bytes with
  | .ok response => decide (payload response = some (id, status, body))
  | .error _ => false

theorem accepts_sound (id status : Nat) (body : String) (bytes : Lakeport.DataCodec.Bytes)
    (h : accepts id status body bytes = true) :
    ∃ response, decodeEffectRespBytes bytes = .ok response ∧ payload response = some (id,status,body) := by
  unfold accepts at h
  generalize hr : decodeEffectRespBytes bytes = result at h
  cases result with
  | error _ => contradiction
  | ok response => exact ⟨response, rfl, of_decide_eq_true h⟩

private def emit (path : System.FilePath) (request : EffectReq) : IO Unit := do
  let .ok bytes := encodeEffectReqBytes request | throw (IO.userError "frontend encode rejected")
  IO.FS.writeBinFile path (Lakeport.DataCodec.toArray bytes)
private def verify (path : System.FilePath) (id : Nat) : IO Unit := do
  let raw ← IO.FS.readBinFile path
  unless accepts id 200 fixture (Lakeport.DataCodec.toList raw) do
    throw (IO.userError "native HTTP response did not contain exact expected id/status/body")
end HttpSpanConsumer

def main (args : List String) : IO Unit := do
  match args with
  | ["emit", dir, url] =>
    IO.FS.createDirAll dir
    HttpSpanConsumer.emit (System.FilePath.mk dir / "sync.req") (.httpPost 1 url HttpSpanConsumer.fixture)
    HttpSpanConsumer.emit (System.FilePath.mk dir / "async.req") (.httpRequest 2 .post url [("X-Test", "span|slash\\ok")] HttpSpanConsumer.fixture)
    IO.println "compiled Lean emitted typed HTTP requests"
  | ["verify", dir] =>
    HttpSpanConsumer.verify (System.FilePath.mk dir / "sync.resp") 1
    HttpSpanConsumer.verify (System.FilePath.mk dir / "async.resp") 2
    IO.println "PASS compiled Lean decoded exact HTTP id/status/NUL/BOM bodies; header policy separate"
  | _ => throw (IO.userError "usage: emit <taskdir> <url> | verify <taskdir>")
#print axioms HttpSpanConsumer.fixture_bytes
#print axioms HttpSpanConsumer.accepts_sound
