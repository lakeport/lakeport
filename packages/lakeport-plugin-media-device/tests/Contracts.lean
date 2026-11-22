import LakeportMediaDevice
open LakeportMediaDevice LakeportEffects

def main : IO Unit := do
  let old := decodeCapabilities "{\"version\":0,\"methods\":[\"v1.device\"],\"streams\":[]}"
  unless old.isNone do throw (IO.userError "old contract enabled")
  unless (decodeCapabilities "{}").isNone do throw (IO.userError "malformed contract enabled")
  let some c := decodeCapabilities "{\"version\":1,\"methods\":[\"v1.device\"],\"streams\":[\"v1.network\"]}"
    | throw (IO.userError "valid contract rejected")
  match admit (some c) .device .init with
  | .ok (.pluginInvoke id plugin method payload, next) =>
    unless id == 1 && next.nextId == 2 && plugin == pluginId && method == "v1.device" && payload == "{}" do
      throw (IO.userError "wrong executed command")
  | _ => throw (IO.userError "productive command absent")
  match admit (some c) .networkChanges .init with
  | .ok (.pluginSubscribe _ _ "v1.network" "{}", _) => pure ()
  | _ => throw (IO.userError "stream command absent")
  match admit (some c) (.vibrate 10001) .init with
  | .error e => unless e.code == .invalidArgs do throw (IO.userError "wrong invalid error")
  | _ => throw (IO.userError "invalid vibrate admitted")
  match admit none .device .init with
  | .error e => unless e.code == .unavailable do throw (IO.userError "wrong old-client error")
  | _ => throw (IO.userError "unnegotiated request admitted")
  IO.println "Compiled Lean admission: success, stream, malformed/old capability, invalid args, missing negotiation passed"
