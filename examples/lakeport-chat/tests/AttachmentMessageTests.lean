import Domain.AttachmentMessage
open Harbor Harbor.AttachmentMessage LakeportTransport

private def check (ok : Bool) (message : String) : IO Unit := unless ok do throw (IO.userError message)
private def endpoint := "https://attachments.example.test"
private def file : Selected := ⟨"draft-1", "photo\n[bad].png", "image/png", "AQID", 3⟩
private def transfer : AttachmentTransfer.State := {
  endpoint, hostCapability := "http-binary.v1", serverCapability := AttachmentTransfer.Contract,
  file := some ⟨file.id, file.name, file.mime, file.base64, ""⟩, uploadedId := file.id }

def main : IO Unit := do
  let prepared := prepare endpoint endpoint transfer file none
  check prepared.isSome "confirmed same-file upload did not prepare a message"
  let some (receipt, link) := prepared | throw (IO.userError "missing link")
  check (link == "photo__bad_.png: https://attachments.example.test/api/attachments/v1/draft-1") "unsafe filename or incorrect URL"
  check (append "" link == link) "attachment-only body empty"
  check (append "hello" link == "hello\n" ++ link) "body association changed text"
  check (prepare endpoint endpoint transfer file (some receipt)).isNone "duplicate association admitted"
  check (prepare endpoint "" transfer file none).isNone "missing recipient-origin consent admitted"
  check (prepare "https://changed.test" endpoint transfer file none).isNone "changed origin admitted"
  check (prepare endpoint endpoint { transfer with unknownOutcome := true } file none).isNone "unknown upload admitted"
  check (prepare endpoint endpoint { transfer with uploadedId := "" } file none).isNone "unconfirmed upload admitted"
  check (prepare endpoint endpoint { transfer with pending := some ⟨5,"op",.upload⟩ } file none).isNone "inflight upload admitted"
  check (prepare endpoint endpoint transfer { file with base64 := "AQIE" } none).isNone "different bytes admitted"
  check (prepare endpoint endpoint transfer { file with id := "another" } none).isNone "different file identity admitted"
  check (prepare endpoint endpoint transfer { file with byteLength := 2 } none).isNone "incomplete local read admitted"
  check (prepare endpoint endpoint { transfer with serverCapability := "" } file none).isNone "old server admitted"
  IO.println "Compiled AttachmentMessage decisions PASS: confirmed same-file link, safe filename, text/attachment-only body, once per receipt; missing consent, stale origin, unknown/pending/unconfirmed upload, changed bytes/ID/length and old server reject. Not a message ACK or recipient download test."
