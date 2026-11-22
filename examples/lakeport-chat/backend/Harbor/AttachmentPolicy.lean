import HarborContract.AttachmentsV1
import LakeportEffects.Types
namespace Harbor.AttachmentPolicy
open Harbor.Contract.AttachmentsV1
/-- Called by the compiled backend before issuing R2 writes or returning object bytes.
Hash calculation, binding metadata, R2 atomic preconditions and TLS are trusted glue. -/
def evaluate (xs : Array String) : Array String := Id.run do
  if xs == #["attachment-capabilities.v1"] then return #[capability, toString maxBytes]
  if xs.size != 7 then return #["error", "Invalid attachment ABI arity"]
  let action := xs[0]!
  let id := xs[1]!
  if !safeId id then return #["error", "Invalid attachment id"]
  if action == "attachment-read.v1" then return #["ok", "read", id]
  if action != "attachment-write.v1" then return #["error", "Unknown attachment operation"]
  let some length := LakeportEffects.parseDecimalNat? xs[3]! | return #["error", "Invalid byte length"]
  if !admitted capability id xs[2]! length then return #["error", "Invalid attachment type or size"]
  -- SHA256 is passed by trusted crypto glue; require the canonical representation.
  let hash := xs[4]!
  if hash.length != 64 || !hash.toList.all (fun c => ('0' ≤ c && c ≤ '9') || ('a' ≤ c && c ≤ 'f')) then
    return #["error", "Invalid content digest"]
  if xs[5]! == "1" then
    if xs[6]! == hash then return #["ok", "reuse", id]
    else return #["error", "Attachment id already has different bytes"]
  else if xs[5]! == "0" then return #["ok", "write", id]
  else return #["error", "Invalid storage snapshot"]

example : evaluate #["attachment-read.v1", "../other", "", "", "", "", ""] =
    #["error", "Invalid attachment id"] := by decide
example : evaluate #["attachment-read.v1", "draft-1", "", "", "", "", ""] =
    #["ok", "read", "draft-1"] := by decide
end Harbor.AttachmentPolicy
