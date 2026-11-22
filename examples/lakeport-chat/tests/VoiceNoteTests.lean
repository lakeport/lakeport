import Domain.VoiceNote

open LakeportEffects LakeportMediaDevice.Audio Harbor.VoiceNote

private def check (label : String) (value : Bool) : IO Unit :=
  unless value do throw (IO.userError label)
private def capsRaw := "{\"version\":1,\"record\":true,\"playback\":true,\"persistence\":true,\"chooseFile\":true,\"maxBytes\":32768,\"maxDurationMs\":8000,\"mime\":\"audio/mp4\",\"foregroundOnly\":true}"
private def fileRaw := "{\"handle\":\"voice-file\",\"name\":\"voice-note.m4a\",\"mime\":\"audio/mp4\",\"byteLength\":4096,\"durationMs\":1000,\"id\":\"persistent\"}"
private def invokeName (commands : List EffectReq) (wanted : String) : Bool :=
  commands.any fun c => match c with | .pluginInvoke _ _ method _ => method == wanted | _ => false

def main : IO Unit := do
  let (checking, commands, n) := step {} (.command .record) 1000
  check "must negotiate before recording" (invokeName commands "audio.capabilities.v1" && n == 1001)
  let (opening, commands, n) := step checking (.effect (.pluginResult 1000 capsRaw)) n
  check "must acquire owner before recording" (opening.subscription == some 1001 && commands.length == 1 && n == 1002)
  let (starting, commands, n) := step opening (.effect (.pluginEvent 1001 0 "{\"owner\":\"native-owner\"}")) n
  check "actual start request" (invokeName commands "audio.record.start.v1" && starting.pending == some (1002,"record.start") && n == 1003)
  let (_, duplicate, nSame) := step starting (.command .record) n
  check "pending command cannot allocate twice" (duplicate.isEmpty && nSame == n)
  let (recording, _, _) := step starting (.effect (.pluginEvent 1001 1 "{\"type\":\"recording\"}")) n
  let (recording, _, _) := step recording (.effect (.pluginResult 1002 "{}")) n
  check "native recording event drives state" (recording.phase == .recording && recording.pending.isNone)
  let (pausing, commands, n) := step recording (.command .pauseRecord) n
  check "pause request" (invokeName commands "audio.record.pause.v1" && n == 1004)
  let (paused, _, _) := step pausing (.effect (.pluginEvent 1001 2 "{\"type\":\"recordingPaused\"}")) n
  let (paused, _, _) := step paused (.effect (.pluginResult 1003 "{}")) n
  check "pause event" (paused.phase == .recordingPaused && paused.pending.isNone)
  let (ready, _, _) := step paused (.effect (.pluginEvent 1001 3 ("{\"type\":\"recorded\"," ++ (fileRaw.drop 1).toString))) n
  check "real descriptor required for ready" (ready.phase == .ready && ready.file.any (fun f => f.byteLength == 4096 && f.durationMs == 1000))
  let (saving, commands, n) := step ready (.command (.save "voice-file")) n
  check "save command" (invokeName commands "audio.note.save.v1")
  let (saved, _, _) := step saving (.effect (.pluginResult 1004 fileRaw)) n
  check "save result identity" (saved.file.any (fun f => f.id == "persistent") && saved.status == "Voice note saved privately")
  let (missingId, _, _) := step saving (.effect (.pluginResult 1004 "{\"handle\":\"voice-file\",\"name\":\"voice-note.m4a\",\"mime\":\"audio/mp4\",\"byteLength\":4096,\"durationMs\":1000}")) n
  check "missing durable identity cannot claim saved" (missingId.status == "Saved voice-note response is missing a persistent ID")
  let (restoring, commands, n) := step saved (.command .restore) n
  check "restore command" (invokeName commands "audio.note.restore.v1")
  let (absent, _, _) := step restoring (.effect (.pluginResult 1005 "{\"absent\":true}")) n
  check "missing saved file is not success" (absent.status == "No saved voice note on this device")
  let (playing, commands, n) := step saved (.command (.play "voice-file")) n
  let playId := playing.pending.map (·.1) |>.getD 0
  check "play command" (invokeName commands "audio.play.v1" && playing.phase == .loading)
  let (ended, _, _) := step playing (.effect (.pluginEvent 1001 4 "{\"type\":\"ended\"}")) n
  let (ended, _, _) := step ended (.effect (.pluginResult playId "{}")) n
  check "late play acknowledgement cannot revive ended playback" (ended.phase == .ready && ended.pending.isNone)
  let (closed, commands, n) := step ended .close n
  check "close releases real subscription and retires pending" (closed.owner.isEmpty && closed.pending.isNone && closed.subscription.isNone && commands.length == 1)
  let (late, commands, nSame) := step closed (.effect (.pluginEvent 1001 5 "{\"type\":\"recording\"}")) n
  check "late event cannot revive closed session" (late.owner.isEmpty && late.phase == .idle && commands.isEmpty && nSame == n)
  let (denied, _, _) := step starting (.effect (.pluginError 1002 .permissionDenied "Microphone permission denied")) n
  check "denial has no file success" (denied.file.isNone && denied.phase == .idle && denied.status == "Microphone permission denied")
  check "oversize descriptor rejected" ((LakeportJson.Json.parse "{\"handle\":\"x\",\"name\":\"x\",\"mime\":\"audio/mp4\",\"byteLength\":32769,\"durationMs\":1}").toOption.bind decodeFile |>.isNone)
  check "image descriptor rejected" ((LakeportJson.Json.parse "{\"handle\":\"x\",\"name\":\"x\",\"mime\":\"image/png\",\"byteLength\":12,\"durationMs\":1}").toOption.bind decodeFile |>.isNone)
  check "duration limit rejected" ((LakeportJson.Json.parse "{\"handle\":\"x\",\"name\":\"x\",\"mime\":\"audio/mp4\",\"byteLength\":12,\"durationMs\":8001}").toOption.bind decodeFile |>.isNone)
  IO.println "PASS compiled voice-note negotiation/command/file admission, pending/late/cancel/denied decisions and codecs"
