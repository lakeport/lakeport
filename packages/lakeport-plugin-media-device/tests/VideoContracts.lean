import LakeportMediaDevice.Video

open LakeportMediaDevice.Video LakeportEffects LakeportJson

private def check (label : String) (ok : Bool) : IO Unit :=
  unless ok do throw (IO.userError label)

private def props : Props := { owner := "owner", id := "movie", source := .asset "fixtures/clip.mp4" }
private def caps : Capabilities := ⟨1, [viewType], ownerEvent⟩

private def Except.isError : Except α β → Bool
  | .error _ => true
  | .ok _ => false

def main : IO Unit := do
  check "missing negotiated capability" ((admit none props).isError)
  check "wrong owner stream" ((admit (some { caps with ownerStream := "v1.capture" }) props).isError)
  check "future capability version" ((admit (some { caps with version := 2 }) props).isError)
  for source in [Source.asset "../clip.mp4", .asset "/tmp/clip.mp4", .asset "foo/%2e%2e/bar",
      .asset "foo\\bar", .asset "clip.mp4?query", .asset "clip.mp4#fragment",
      .remote "file:/tmp/clip.mp4", .remote "https://", .handle ""] do
    check "invalid source admitted" ((admit (some caps) { props with source }).isError)
  for bad in [{ props with owner := "" }, { props with id := "" },
      { props with volumePermille := 1001 }, { props with ratePermille := 4001 },
      { props with progressMs := 49 }, { props with progressMs := 5001 },
      { props with seek := some ("", 1) }, { props with seek := some ("seek", 86400001) }] do
    check "invalid props admitted" ((admit (some caps) bad).isError)
  let encoded ← match admit (some caps) { props with seek := some ("seek1", 500) } with
    | .error e => throw (IO.userError e.message)
    | .ok value => pure value
  let j ← match Json.parse encoded with
    | .error _ => throw (IO.userError "props JSON parse failed")
    | .ok j => pure j
  check "asset URI" (j.getObjValAs? String "src" == .ok "asset:/fixtures/clip.mp4")
  check "default pause" (j.getObjValAs? Bool "paused" == .ok true)
  check "seek token" (j.getObjValAs? String "seekId" == .ok "seek1")
  check "seek position" (j.getObjValAs? Nat "seekMillis" == .ok 500)
  check "decode capabilities" (decodeCapabilities "{\"version\":1,\"views\":[\"dev.lakeport.media.video\"],\"ownerStream\":\"media.owner.v1\"}" == some caps)
  check "future capabilities rejected" ((decodeCapabilities "{\"version\":2,\"views\":[],\"ownerStream\":\"media.owner.v1\"}").isNone)
  match decodeEvent "{\"id\":\"movie\",\"type\":\"progress\",\"position\":0.125,\"duration\":1.5}" with
  | some (.view id kind fields) =>
    check "event identity" (id == "movie" && kind == "progress")
    check "fractional event fields retained" ((fields.getObjVal? "position").toOption.isSome)
  | _ => throw (IO.userError "valid native progress rejected")
  check "unknown event rejected" ((decodeEvent "{\"id\":\"movie\",\"type\":\"pretendSuccess\"}").isNone)
  check "empty owner rejected" ((decodeEvent "{\"owner\":\"\"}").isNone)
  IO.println "PASS compiled video admission, props codec and native event decoding"
