import LakeportTransport.EventSourceClient
open LakeportEffects LakeportTransport
abbrev Client := EventSource.Client.State
private def exchange (effect : EffectReq) : IO EffectResp := do
  if let .sleepMs id ms := effect then
    IO.sleep ms.toUInt32
    return .timerFired id
  let (id, method, payload) ← match effect with
    | .pluginInvoke id _ method payload => pure (id, method, payload)
    | .pluginSubscribe id _ event payload => pure (id, "subscribe:" ++ event, payload)
    | .pluginUnsubscribe id subId => pure (id, "unsubscribe", toString subId)
    | _ => throw (IO.userError "unexpected EventSource effect")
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
private def observed (event : EventSource.Event) : IO Unit := do
  let output ← IO.getStdout
  output.putStrLn (WirePack.packPair "0" (WirePack.packPair "observed" (encodeBase64 event.data.toUTF8)))
  output.flush
private def drive : Nat → Client → List EffectReq → List EventSource.Client.Notice → Nat → List EventSource.Event → List (String × Bool) → IO (Client × Nat × List EventSource.Event × List (String × Bool))
  | 0,_,_,_,_,_,_ => throw (IO.userError "EventSource effect budget exhausted")
  | fuel+1,state,effects,notices,next,seen,failures => do
    let mut seen := seen
    let mut failures := failures
    for notice in notices do
      if let .message event := notice then
        seen := seen ++ [event]
        observed event
      if let .error failure reconnecting := notice then failures := failures ++ [(failure.message,reconnecting)]
    match effects with
    | [] => return (state,next,seen,failures)
    | effect :: effects =>
      let (state,more,notices,next) := EventSource.Client.step state (.effect (← exchange effect)) next
      drive fuel state (effects++more) notices next seen failures
def main (args : List String) : IO Unit := do
  let (url,mode) ← match args with
    | [url] => pure (url,"normal")
    | [url,mode] => pure (url,mode)
    | _ => throw (IO.userError "real SSE URL required")
  let (state,effects,notices,next) := EventSource.Client.step {} (.start { url,timeoutMs := if mode == "wire-budget" then 300000 else 10000 }) 1
  let (state,next,seen,failures) ← drive 40000 state effects notices next [] []
  unless state.phase == .closed && state.ownerSub.isNone && state.pending.isNone do
    throw (IO.userError "204 did not dispose owner/terminal state")
  let expected := if mode == "terminal" then [⟨"message","ok",""⟩] else if mode == "batch" then List.replicate 1000 ⟨"message","x",""⟩ else if mode == "network" then [⟨"message","before","network"⟩,⟨"message","after","network"⟩]
    else if mode == "mime" || mode == "wire-budget" then []
    else [⟨"custom","hello\nworld","first"⟩,⟨"message","\uFFFDA","carry"⟩,⟨"message","second",""⟩]
  unless seen == expected do throw (IO.userError s!"actual SSE event fields differ: {repr seen}")
  if mode == "terminal" then
    unless failures == [("LINE_LIMIT",false)] do throw (IO.userError s!"terminal prefix failure differs: {repr failures}")
  if mode == "network" then
    unless failures.any (fun (message,reconnecting) => reconnecting && (message == "NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME" || message == "TRUNCATED_HTTP_BODY")) do
      throw (IO.userError s!"native connection loss did not pass actual reconnect branch: {repr failures}")
  if mode == "mime" then
    unless failures == [("EVENTSOURCE_HTTP_STATUS_OR_MIME",false)] do
      throw (IO.userError "bad MIME did not terminate without retry")
  if mode == "wire-budget" then
    unless failures == [("EVENTSOURCE_EOF",true),("EVENTSOURCE_REQUEST_WIRE_LIMIT",false)] do
      throw (IO.userError s!"oversized ID was not stopped before native reconnect: {repr failures}")
  let owner : ScopedStream.Owner := ⟨"12345678-1234-1234-1234-123456789abc",4,24576,1048576⟩
  unless (EventSource.Client.RestrictedPlaneReference.boundedOpen owner {id := "wire",url := "https://example.com/events"}).isSome do
    throw (IO.userError "bounded EventSource request rejected")
  let hugeHeader := String.ofList (List.replicate 60000 'x')
  unless (EventSource.Client.RestrictedPlaneReference.boundedOpen owner {id := "wire",url := "https://example.com/events",headers := [("Last-Event-ID",hugeHeader)]}).isNone do
    throw (IO.userError "oversized reconnect effect crossed wire admission")
  let (denied,effects,notices,_) := EventSource.Client.step {} (.start {url,withCredentials := true}) next
  unless denied.phase == .closed && effects.isEmpty && notices.length == 1 do
    throw (IO.userError "unsupported credentials did not reject before effects")
  let (closed,_,_,next) := EventSource.Client.step state .close next
  let (late,effects,notices,_) := EventSource.Client.step closed (.effect (.timerFired 1)) next
  unless late.phase == .closed && effects.isEmpty && notices.isEmpty do
    throw (IO.userError "stale timer reconnected closed client")
  (← IO.getStderr).putStrLn s!"PASS actual compiled Lean EventSource mode={mode}: mode-specific fields/state, wire-budget admission, owner disposal, credentials and stale-timer guards"
