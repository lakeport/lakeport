import Domain.AttachmentTransfer
/-! Named plaintext links preserve the installed-client message body contract.
Only a confirmed upload of the same local bytes can become a message attachment.
The application records the receipt only after its existing reducer enqueues Send.
Outbox retries reuse that stored body; this helper never handles retry actions. -/
namespace Harbor.AttachmentMessage

structure Receipt where
  endpoint : String
  id : String
  bytes : ByteArray
  deriving DecidableEq, Inhabited

structure Selected where
  id : String
  name : String
  mime : String
  base64 : String
  byteLength : Nat
  deriving Repr, Inhabited

def filename (raw : String) : String :=
  let safe := String.ofList ((raw.toList.take 80).map fun c =>
    if c.toNat < 128 && (c.isAlphanum || c == '.' || c == '-' || c == '_' || c == ' ')
      then c else '_')
  if safe.isEmpty then "attachment" else safe

/-- Consent binds the actual origin, not a mutable checkbox independent of it.
It is a user assertion of recipient reachability, not a DNS/network proof.
Loopback origin consent is explicitly labeled local-test-only by the app. -/
def prepare (endpoint consent : String) (transfer : AttachmentTransfer.State)
    (file : Selected) (consumed : Option Receipt) : Option (Receipt × String) := do
  if endpoint != consent || endpoint != transfer.endpoint || !AttachmentTransfer.ready transfer ||
      transfer.pending.isSome || transfer.unknownOutcome || file.id.isEmpty ||
      transfer.uploadedId != file.id then none else do
    let uploaded ← transfer.file
    if uploaded.id != file.id || uploaded.mime != file.mime then none else do
      let bytes ← LakeportTransport.decodeBase64 file.base64
      let sent ← LakeportTransport.decodeBase64 uploaded.base64
      if bytes != sent || bytes.size != file.byteLength || bytes.isEmpty then none else
      let receipt : Receipt := ⟨endpoint, file.id, bytes⟩
      if consumed == some receipt then none else
        some (receipt, filename file.name ++ ": " ++ endpoint ++ "/api/attachments/v1/" ++ file.id)

def append (body link : String) : String :=
  if body.isEmpty then link else body ++ "\n" ++ link

theorem unconsented_rejected (e c : String) (t : AttachmentTransfer.State)
    (f : Selected) (r : Option Receipt) (h : (e != c) = true) :
    prepare e c t f r = none := by simp [prepare, h]

theorem stale_endpoint_rejected (e c : String) (t : AttachmentTransfer.State)
    (f : Selected) (r : Option Receipt) (h : (e != t.endpoint) = true) :
    prepare e c t f r = none := by simp [prepare, h, Bool.or_true]

theorem unknown_outcome_rejected (e c : String) (t : AttachmentTransfer.State)
    (f : Selected) (r : Option Receipt) (h : t.unknownOutcome = true) :
    prepare e c t f r = none := by simp [prepare, h, Bool.or_true]

end Harbor.AttachmentMessage
