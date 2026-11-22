import LakeportTransport.ScopedStream
open LakeportEffects LakeportTransport
private def exchange (effect : EffectReq) : IO EffectResp := do
  let (id, method, payload) ← match effect with
    | .pluginInvoke id _ method payload => pure (id, method, payload)
    | .pluginSubscribe id _ event payload => pure (id, "subscribe:" ++ event, payload)
    | .pluginUnsubscribe id subId => pure (id, "unsubscribe", toString subId)
    | _ => throw (IO.userError "unexpected effect")
  let output ← IO.getStdout
  output.putStrLn (WirePack.packPair (toString id) (WirePack.packPair method (encodeBase64 payload.toUTF8)))
  output.flush
  let raw := (← (← IO.getStdin).getLine).trimAscii.toString
  let some bytes := decodeBase64 raw | throw (IO.userError "invalid native envelope")
  let some text := String.fromUTF8? bytes | throw (IO.userError "invalid native UTF8")
  let some (code, body) := WirePack.unpackPair text | throw (IO.userError "invalid native result")
  if code == "ok" then return .pluginResult id body
  if code == "event" then return .pluginEvent id 0 body
  let some tag := parseDecimalNat? code | throw (IO.userError "invalid error code")
  let some code := PluginErrorCode.ofTag? tag | throw (IO.userError "unknown error code")
  return .pluginError id code body
private def invoke (m : PluginMethod A B) (g : EffectIdGen) (request : A) : IO (B × EffectIdGen) := do
  let (effect, next) := m.invoke g request
  match m.settle? g.nextId (← exchange effect) with
  | some (.ok value) => return (value, next)
  | some (.rejected e) => throw (IO.userError e.message)
  | none => throw (IO.userError "unmatched response")
private def drain : Nat → ScopedStream.Cursor → EffectIdGen → ByteArray → IO (ByteArray × EffectIdGen)
  | 0, _, _, _ => throw (IO.userError "stream effect budget exhausted")
  | fuel+1, cursor, g, bytes => do
    let r : ScopedStream.Read := ⟨cursor.owner.epoch, cursor.resource.id, cursor.base.offset, 24576⟩
    let (chunk, next) ← invoke ScopedStream.readStream g r
    let some admitted := ScopedStream.accept cursor r chunk | throw (IO.userError "actual scoped Lean cursor rejected host chunk")
    unless ScopedStream.accept (ScopedStream.revoke cursor) r chunk == none do
      throw (IO.userError "revoked cursor accepted chunk")
    let some body := decodeBase64 chunk.dataBase64 | throw (IO.userError "invalid binary chunk")
    if admitted.base.closed then return (bytes ++ body, next)
    else drain fuel admitted next (bytes ++ body)
def main (args : List String) : IO Unit := do
  let [url, fixture] := args | throw (IO.userError "URL and fixture required")
  let expected ← IO.FS.readBinFile fixture
  let (subscription, g) := ScopedStream.ownerSession.subscribe ⟨1⟩ ()
  let some (_, .ok owner) := ScopedStream.ownerSession.matchEvent? 1 (← exchange subscription)
    | throw (IO.userError "owner subscription rejected")
  let (cap, g) ← invoke ScopedStream.capabilities g ()
  let request : ScopedStream.Open := ⟨owner.epoch, { id := "compiled-owned", url, timeoutMs := 10000, maxBytes := expected.size }⟩
  let some _ := ScopedStream.admittedOpen cap owner g request | throw (IO.userError "scoped stream not advertised")
  let (opened, g) ← invoke ScopedStream.openStream g request
  unless opened.status == 200 do throw (IO.userError "unexpected HTTP status")
  let some cursor := ScopedStream.start owner opened expected.size | throw (IO.userError "owner mismatch")
  let (bytes, g) ← drain 10000 cursor g ByteArray.empty
  unless bytes == expected do throw (IO.userError "stream bytes differ")
  let (unsub, g) := g.pluginUnsubscribe 1
  let _ ← exchange unsub
  let (effect, _) := ScopedStream.openStream.invoke g request
  let some (.rejected e) := ScopedStream.openStream.settle? g.nextId (← exchange effect)
    | throw (IO.userError "disposed owner accepted new open")
  unless e.code == .cancelled do throw (IO.userError "unexpected stale owner error")
  (← IO.getStderr).putStrLn s!"PASS compiled Lean scoped JSON codec/cursor through actual host: {bytes.size} exact bytes, bounded admission, subscription and disposed-owner rejection"
