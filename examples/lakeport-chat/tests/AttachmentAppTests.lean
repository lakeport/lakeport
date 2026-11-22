import App
open Harbor LakeportEffects
private def check (ok : Bool) (message : String) : IO Unit := unless ok do throw (IO.userError message)
private def photo : MediaAttachments.File := ⟨"live", "photo.png", "image/png", 3, "draft-1", "AQID"⟩
private def source : App.AppState := {
  chat := { initialState with booted := true, endpoint := "https://attachments.example.test", live := false }
  media := { file := some photo, offset := 3 }
  transfer := {
    endpoint := "https://attachments.example.test"
    hostCapability := "http-binary.v1"
    serverCapability := AttachmentTransfer.Contract
    file := some ⟨photo.id,photo.name,photo.mime,photo.base64,""⟩
    uploadedId := photo.id }
  attachmentConsent := "https://attachments.example.test" }
def main : IO Unit := do
  let (sent, _) := App.press source (12, "")
  check (sent.chat.outbox.length == source.chat.outbox.length + 1) "Send did not enqueue once"
  check sent.attachmentConsumed.isSome "Actual enqueue did not consume receipt"
  let some entry := sent.chat.outbox.getLast? | throw (IO.userError "missing queued payload")
  match entry.payload with
  | .send _ _ _ _ _ body => check (body == "photo.png: https://attachments.example.test/api/attachments/v1/draft-1") "wrong attachment-only stored body"
  | _ => throw (IO.userError "wrong queued command")
  let (again, _) := App.press sent (12, "")
  check (again.chat.outbox == sent.chat.outbox) "Repeated Send appended/sent attachment again"
  let (retry, _) := step sent.chat .retryOutbox
  check (retry.outbox.map (·.payload) == sent.chat.outbox.map (·.payload)) "retry changed exact stored body"
  check (retry.outbox.map Outbox.keyOf == sent.chat.outbox.map Outbox.keyOf) "retry changed message identity"
  let (changed, _) := App.edit source 8 "https://changed.example.test"
  check (changed.attachmentConsent.isEmpty && !AttachmentTransfer.ready changed.transfer) "endpoint change retained admission"
  let (reconnect, _) := App.run source [.connect]
  check (reconnect.attachmentConsent.isEmpty && !AttachmentTransfer.ready reconnect.transfer) "reconnect retained admission"
  let voiceChannels := source.chat.channels.map fun c => if c.id == source.chat.channel then { c with kind := .voice } else c
  let (blocked, _) := App.press { source with chat := { source.chat with channels := voiceChannels } } (12, "")
  check (blocked.attachmentConsumed.isNone && blocked.chat.outbox == source.chat.outbox) "rejected send consumed photo"
  IO.println "Compiled actual App.press/ChatState PASS: attachment-only Send enqueues exact named link once, repeated Send/retry preserve body+identity, endpoint/reconnect invalidate admission, rejected send cannot consume receipt. Native UI/server delivery remain separate gates."
