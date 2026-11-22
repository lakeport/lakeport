import LakeportEffects.Codec

open LakeportEffects

private def hex (bytes : List UInt8) : String :=
  String.ofList (bytes.flatMap fun byte =>
    let digits := "0123456789abcdef".toList.toArray
    [digits[byte.toNat / 16]!, digits[byte.toNat % 16]!])

def main : IO Unit := do
  let errors := [EffectError.unavailable, .denied, .resource, .failed]
  let values : List EffectResp :=
    [.kvValue 37 (.ok none), .kvValue 37 (.ok (some "")),
     .kvValue 37 (.ok (some "猫\u0000😀é")), .kvAck 37 "key\u0000猫" (.ok ()),
     .clipboardAck 37 (.ok ()), .hapticAck 37 (.ok ()), .timerFired 37] ++
    errors.flatMap (fun error =>
      [.kvValue 37 (.error error), .kvAck 37 "key\u0000猫" (.error error),
       .clipboardAck 37 (.error error), .hapticAck 37 (.error error)])
  for value in values do
    match encodeEffectRespBytes value with
    | .error error => throw (IO.userError s!"{reprStr error}")
    | .ok bytes =>
      if decodeEffectRespBytes bytes != .ok value then
        throw (IO.userError "Lean effect roundtrip failed")
      let (kind, id, status, body) := value.toTuple
      IO.println s!"{kind}|{id}|{status}|{hex body.toUTF8.data.toList}|{hex bytes}"
