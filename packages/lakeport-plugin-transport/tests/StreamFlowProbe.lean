import LakeportTransport.Stream
open LakeportEffects LakeportTransport
private def exchange (effect : EffectReq) : IO EffectResp := do
  let .pluginInvoke id _ method payload := effect | throw (IO.userError "unexpected effect")
  let output ← IO.getStdout
  output.putStrLn (WirePack.packPair (toString id) (WirePack.packPair method (encodeBase64 payload.toUTF8)))
  output.flush
  let raw := (← (← IO.getStdin).getLine).trimAscii.toString
  let some bytes := decodeBase64 raw | throw (IO.userError "invalid native envelope")
  let some text := String.fromUTF8? bytes | throw (IO.userError "invalid native UTF8")
  let some (code, body) := WirePack.unpackPair text | throw (IO.userError "invalid native result")
  if code == "ok" then return .pluginResult id body
  let some tag := parseDecimalNat? code | throw (IO.userError "invalid error code")
  let some code := PluginErrorCode.ofTag? tag | throw (IO.userError "unknown error code")
  return .pluginError id code body
private def invoke (m : PluginMethod A B) (g : EffectIdGen) (request : A) : IO (B × EffectIdGen) := do
  let (effect, next) := m.invoke g request
  match m.settle? g.nextId (← exchange effect) with
  | some (.ok value) => return (value, next)
  | some (.rejected e) => throw (IO.userError e.message)
  | none => throw (IO.userError "unmatched response")
private def drain : Nat → String → Stream.Cursor → EffectIdGen → ByteArray → IO ByteArray
  | 0, _, _, _, _ => throw (IO.userError "stream effect budget exhausted")
  | fuel+1, handle, cursor, g, bytes => do
    let (chunk, next) ← invoke Stream.readStream g ⟨handle, 24576⟩
    let some admitted := Stream.accept cursor chunk | throw (IO.userError "actual Lean cursor rejected host chunk")
    let some body := decodeBase64 chunk.bodyBase64 | throw (IO.userError "invalid binary chunk")
    if admitted.closed then return bytes ++ body
    else drain fuel handle admitted next (bytes ++ body)
def main (args : List String) : IO Unit := do
  let [url, fixture] := args | throw (IO.userError "URL and fixture required")
  let expected ← IO.FS.readBinFile fixture
  let (cap, g) ← invoke Stream.capability ⟨1⟩ ()
  let request : Request := { id := "compiled-stream", url, timeoutMs := 10000, maxBytes := expected.size }
  let some _ := Stream.admittedOpen cap g request | throw (IO.userError "stream not advertised for requested method")
  let (opened, g) ← invoke Stream.openStream g request
  unless opened.status == 200 do throw (IO.userError "unexpected HTTP status")
  let bytes ← drain 10000 opened.handle { limit := expected.size } g ByteArray.empty
  unless bytes == expected do throw (IO.userError "stream bytes differ")
  (← IO.getStderr).putStrLn s!"PASS compiled Lean stream cursor and codec through actual host: {bytes.size} exact bytes, ordered bounded admission and EOF"
