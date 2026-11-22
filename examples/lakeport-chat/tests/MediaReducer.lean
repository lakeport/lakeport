import Domain.MediaAttachments
open Harbor.MediaAttachments LakeportEffects

def ensure (ok : Bool) (message : String) : IO Unit := unless ok do throw (IO.userError message)
def main : IO Unit := do
  let (opening, commands, n) := step {} (.open "library") 10
  ensure (commands == [.pluginSubscribe 10 plugin "attachment.owner.v1" "{}"]) "missing owner creation"
  let (picking, _, n) := step opening (.effect (.pluginEvent 10 0 "{\"owner\":\"opaque-owner\"}")) n
  ensure (picking.pending == some (11,"pick")) "missing actual pick command"
  let descriptor := "{\"handle\":\"opaque-file\",\"mime\":\"image/png\",\"name\":\"photo.png\",\"byteLength\":3}"
  let (reading, _, n) := step picking (.effect (.pluginResult 11 descriptor)) n
  ensure (reading.pending == some (12,"read")) "missing bounded read"
  let chunk := "{\"offset\":0,\"byteLength\":3,\"eof\":true,\"base64\":\"AQID\"}"
  let (persisting, _, n) := step reading (.effect (.pluginResult 12 chunk)) n
  ensure (persisting.pending == some (13,"persist")) "missing durable copy"
  let (ready, _, n) := step persisting (.effect (.pluginResult 13 "{\"id\":\"durable-id\"}")) n
  ensure (ready.file.any fun f => f.base64 == "AQID" && f.id == "durable-id") "productive photo success absent"
  let (saving, saveCommands, n) := step ready (.save "Draft") n
  ensure (saving.pending == some (14,"draft.save") && saveCommands.length == 1) "draft persistence not issued"
  let (saved, _, n) := step saving (.effect (.pluginResult 14 "{}")) n
  ensure (saved.status == "Draft saved on this device") "draft not settled"
  let (cancelled, cancelCommands, n) := step saved .cancel n
  ensure (cancelCommands.length == 1 && cancelled.pending.isNone && cancelled.owner.isEmpty) "cancel retains authority"
  let (late, lateCommands, _) := step cancelled (.effect (.pluginResult 14 "{}")) n
  ensure (lateCommands.isEmpty && late.status == cancelled.status) "late completion changed cancelled state"
  let (denied, _, _) := step picking (.effect (.pluginError 11 .permissionDenied "denied")) 12
  ensure (denied.status == "denied" && denied.file.isNone) "permission denial produced photo"
  let huge := "{\"handle\":\"x\",\"mime\":\"image/png\",\"name\":\"huge.png\",\"byteLength\":32769}"
  let (oversize, emitted, _) := step picking (.effect (.pluginResult 11 huge)) 12
  ensure (emitted.isEmpty && oversize.file.isNone) "oversized photo admitted"
  let (_, duplicate, _) := step opening (.open "library") 11
  ensure duplicate.isEmpty "duplicate owner subscription admitted"
  let (_, replaced, _) := step ready (.open "library") 14
  ensure (replaced.any fun r => match r with | .pluginInvoke _ _ "attachment.release.v1" _ => true | _ => false) "replaced file not released"
  IO.println "Compiled MediaAttachments reducer: successful selection/read/persist/save, bounded rejection, permission denial, cancel/late completion, duplicate owner and replacement cleanup passed"
