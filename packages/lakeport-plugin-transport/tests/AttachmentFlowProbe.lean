import Domain.AttachmentTransfer
open LakeportEffects LakeportTransport Harbor.AttachmentTransfer
private def require (condition : Bool) (message : String) : IO Unit :=
  unless condition do throw (IO.userError message)
private def exchange (effect : EffectReq) : IO EffectResp := do
  let .pluginInvoke id _ method payload := effect | throw (IO.userError "unexpected effect")
  let out ← IO.getStdout
  out.putStrLn (WirePack.packPair (toString id) (WirePack.packPair method (encodeBase64 payload.toUTF8)))
  out.flush
  let input ← IO.getStdin
  let raw := (← input.getLine).trimAscii.toString
  let some bytes := decodeBase64 raw | throw (IO.userError "invalid native probe response base64")
  let some wire := String.fromUTF8? bytes | throw (IO.userError "invalid native UTF8")
  let some (code, payload) := WirePack.unpackPair wire | throw (IO.userError "invalid response envelope")
  if code == "ok" then return .pluginResult id payload
  let some n := parseDecimalNat? code | throw (IO.userError "invalid rejection code")
  let some code := PluginErrorCode.ofTag? n | throw (IO.userError "unknown rejection code")
  return .pluginError id code payload
private def drain : Nat → State → List EffectReq → Nat → IO (State × Nat)
  | 0, _, _, _ => throw (IO.userError "effect budget exceeded")
  | _+1, state, [], next => pure (state,next)
  | fuel+1, state, command :: tail, next => do
    let response ← exchange command
    let (state, follow, next) := step state (.effect response) next
    drain fuel state (tail ++ follow) next
private def act (state : State) (event : Event) (next : Nat) : IO (State × Nat) := do
  let (state, commands, next) := step state event next
  drain 10 state commands next

def main (args : List String) : IO Unit := do
  let [endpoint, image, durableId] := args | throw (IO.userError "endpoint image durableId required")
  let bytes ← IO.FS.readBinFile image
  require (bytes.size ≤ Harbor.Contract.AttachmentsV1.maxBytes) "fixture exceeds app bound"
  let (state,next) ← act {} (.configure endpoint) 100
  let (state,next) ← act state .probe next
  require (ready state) state.status
  let (state,next) ← act state (.upload ⟨durableId, "native.png", "image/png", encodeBase64 bytes, ""⟩) next
  require (state.uploadedId == durableId) state.status
  let (state,next) ← act state (.download durableId) next
  let some file := state.downloaded | throw (IO.userError state.status)
  require (file.id == durableId && decodeBase64 file.base64 == some bytes) "download identity/bytes differ"
  let (state, commands, next) := step state (.upload ⟨durableId, "native.png", "image/png", encodeBase64 bytes, ""⟩) next
  require (!commands.isEmpty) "second upload not issued"
  let (cancelled, cancelCommands, next) := step state .cancel next
  require (cancelled.pending.isNone && cancelled.unknownOutcome) "cancel did not retire local pending"
  -- Do not issue the cancelled write: exercise late success admission directly.
  let late := step cancelled (.effect (.pluginResult (next-2) (encodeResponse ⟨201, endpoint, [], encodeBase64 durableId.toUTF8⟩))) next
  require (late.1.pending.isNone && late.1.unknownOutcome) "late success changed cancelled result"
  let _ := cancelCommands
  (← IO.getStderr).putStrLn s!"PASS compiled Lean AttachmentTransfer -> native adapter -> real chat service; {bytes.size} bytes, same durable identity; cancelled late reply rejected"
