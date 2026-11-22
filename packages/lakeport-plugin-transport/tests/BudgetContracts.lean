import LakeportTransport.EventSourceClient
open LakeportEffects LakeportTransport

def main : IO Unit := do
  let owner : ScopedStream.Owner := ⟨"12345678-1234-1234-1234-123456789abc",4,262144,1048576⟩
  for size in [63999,64000,64001,65535,65536,65537,131071,262144] do
    let bytes := ByteArray.mk ((List.range size).map (fun n => UInt8.ofNat (n % 256))).toArray
    let body := encodeBase64 bytes
    unless decodeBase64 body == some bytes do throw (IO.userError "binary fidelity")
    let request : ScopedStream.Open := ⟨owner.epoch, {id := "budget", method := .post, url := "https://example.com/λ", bodyBase64 := body, maxBytes := 1048576}⟩
    let some (effect, _) := ScopedStream.admittedOpen "http-pull-owned.v2" owner ⟨1⟩ request
      | throw (IO.userError s!"canonical request admission failed at {size}")
    let .ok encoded := encodeEffectReqBytes effect | throw (IO.userError "canonical encode")
    unless (decodeEffectReqBytes encoded).isOk do throw (IO.userError "canonical decode")
    let chunk : ScopedStream.Chunk := ⟨owner.epoch,"resource",0,body,false⟩
    let cursor : ScopedStream.Cursor := ⟨owner,⟨owner.epoch,"resource","application/octet-stream",none⟩,{},true⟩
    let some next := ScopedStream.accept cursor ⟨owner.epoch,"resource",0,262144⟩ chunk
      | throw (IO.userError s!"negotiated read failed at {size}")
    unless next.base.offset == size do throw (IO.userError "offset")
    unless (ScopedStream.accept (ScopedStream.revoke cursor) ⟨owner.epoch,"resource",0,262144⟩ chunk).isNone do
      throw (IO.userError "revoked read")
    let response := EffectResp.pluginResult 1 body
    let .ok encoded := encodeEffectRespBytes response | throw (IO.userError "response encode")
    unless (decodeEffectRespBytes encoded).isOk do throw (IO.userError "response decode")
  let request : ScopedStream.Open := ⟨owner.epoch, {id := "expanded",url := "https://example.com/", headers := [("X",String.ofList (List.replicate 200000 '\x00'))]}⟩
  unless (ScopedStream.admittedOpen "http-pull-owned.v2" owner ⟨1⟩ request).isNone do
    throw (IO.userError "JSON expansion must refuse in full")
  IO.println "PASS canonical LPDT request/response, binary/NUL/Unicode boundaries, negotiated cursor/revoke and JSON expansion refusal"
