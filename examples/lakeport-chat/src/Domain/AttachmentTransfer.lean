import LakeportTransport.Binary
import HarborContract.AttachmentsV1
/-! Actual chat attachment transfer decisions. UI/file ownership remains in MediaAttachments.
No automatic upload replay after unknown outcome; retry retains the durable ID. -/
namespace Harbor.AttachmentTransfer
open LakeportEffects LakeportTransport
abbrev Contract := Harbor.Contract.AttachmentsV1.capability
structure File where
  id : String
  name : String
  mime : String
  base64 : String
  previewUri : String := ""
  deriving Repr, DecidableEq, Inhabited
inductive Kind where
  | hostProbe | serverProbe | upload | download
  deriving Repr, DecidableEq, Inhabited
structure Pending where
  reqId : Nat
  operationId : String
  kind : Kind
  deriving Repr, DecidableEq, Inhabited
structure State where
  endpoint : String := ""
  hostCapability : String := ""
  serverCapability : String := ""
  pending : Option Pending := none
  file : Option File := none
  downloaded : Option File := none
  uploadedId : String := ""
  downloadId : String := ""
  status : String := "Attachment transfer unavailable until checked"
  unknownOutcome : Bool := false
  deriving Repr, Inhabited
inductive Event where
  | configure (endpoint : String)
  | probe
  | upload (file : File)
  | download (id : String)
  | cancel
  | effect (response : EffectResp)
  deriving Repr

/-- Strict base origin only: never append object paths to userinfo, query, fragment
or an arbitrary file scheme. Full URL parsing remains trusted host validation. -/
def validEndpoint (e : String) : Bool :=
  let rest := if e.startsWith "https://" then e.drop 8 |>.toString
    else if e.startsWith "http://" then e.drop 7 |>.toString else ""
  !rest.isEmpty && rest.toList.all (fun c =>
    (c.isAlphanum && c.toNat < 128) || c == '.' || c == '-' || c == ':' || c == '[' || c == ']')

def ready (s : State) : Bool :=
  validEndpoint s.endpoint && admitsMethod s.hostCapability .put && s.serverCapability == Contract
private def failure (s : State) (message : String) (unknown := false) : State :=
  { s with pending := none, status := message, unknownOutcome := unknown }
private def send (s : State) (kind : Kind) (next : Nat) (r : Request) : State × List EffectReq × Nat :=
  let p := requestMethod.invoke ⟨next⟩ r
  ({ s with pending := some ⟨next, r.id, kind⟩, status := "Transferring attachment", unknownOutcome := false }, [p.1], p.2.nextId)
private def bodyText (r : Response) : Option String := do
  String.fromUTF8? (← decodeBase64 r.bodyBase64)
private def httpOk (r : Response) : Bool := 200 ≤ r.status && r.status < 300
private def cancelEffects (s : State) (next : Nat) : List EffectReq × Nat :=
  match s.pending with
  | some p => if p.kind == .hostProbe then ([], next) else
      let r := cancelMethod.invoke ⟨next⟩ p.operationId
      ([r.1], r.2.nextId)
  | none => ([], next)

def step (s : State) (event : Event) (next : Nat) : State × List EffectReq × Nat :=
  match event with
  | .configure endpoint =>
    let (commands, n) := cancelEffects s next
    ({ endpoint, status := if validEndpoint endpoint then "Check attachment support" else "Invalid HTTP origin" }, commands, n)
  | .probe =>
    if s.pending.isSome || !validEndpoint s.endpoint then (s, [], next) else
    let r := capabilitiesMethod.invoke ⟨next⟩ ()
    ({ s with pending := some ⟨next, "", .hostProbe⟩, serverCapability := "", hostCapability := "", status := "Checking attachment support" }, [r.1], r.2.nextId)
  | .cancel =>
    let (commands, n) := cancelEffects s next
    (failure s "Cancelled locally; remote upload outcome may be unknown" (s.pending.any (fun p => p.kind == .upload)), commands, n)
  | .upload file =>
    if s.pending.isSome then (s, [], next) else
    match decodeBase64 file.base64 with
    | none => (failure s "Invalid attachment binary encoding", [], next)
    | some bytes =>
      if !ready s || !Harbor.Contract.AttachmentsV1.admitted s.serverCapability file.id file.mime bytes.size ||
          file.name.utf8ByteSize > 1024 then (failure s "Attachment unsupported or too large", [], next) else
      send { s with file := some file, uploadedId := "" } .upload next {
        id := "attachment-" ++ toString next, method := .put,
        url := s.endpoint ++ "/api/attachments/v1/" ++ file.id,
        headers := [("Content-Type", file.mime), ("X-Harbor-Filename", encodeBase64 file.name.toUTF8)],
        bodyBase64 := file.base64, maxBytes := Harbor.Contract.AttachmentsV1.maxBytes }
  | .download id =>
    if s.pending.isSome then (s, [], next) else
    if !ready s || !Harbor.Contract.AttachmentsV1.safeId id then (failure s "Attachment unavailable", [], next) else
      send { s with downloaded := none, downloadId := id } .download next {
        id := "attachment-" ++ toString next, method := .get,
        url := s.endpoint ++ "/api/attachments/v1/" ++ id, maxBytes := Harbor.Contract.AttachmentsV1.maxBytes }
  | .effect response =>
    match s.pending with
    | none => (s, [], next)
    | some pending =>
      if pending.kind == .hostProbe then
        match capabilitiesMethod.settle? pending.reqId response with
        | none => (s, [], next)
        | some (.rejected e) => (failure s e.message, [], next)
        | some (.ok cap) =>
          if !admitsMethod cap .put then (failure s "Binary HTTP unavailable on this host", [], next) else
          send { s with hostCapability := cap } .serverProbe next {
            id := "attachment-" ++ toString next, url := s.endpoint ++ "/api/attachments/v1/capabilities", maxBytes := 1024 }
      else
        match requestMethod.settle? pending.reqId response with
        | none => (s, [], next)
        | some (.rejected e) => (failure s e.message (pending.kind == .upload), [], next)
        | some (.ok r) =>
          if !httpOk r then (failure s ("Attachment HTTP error " ++ toString r.status) (pending.kind == .upload), [], next) else
          match pending.kind with
          | .serverProbe =>
            if bodyText r == some Contract then
              ({ s with pending := none, serverCapability := Contract, status := "Attachments ready" }, [], next)
            else (failure s "Backend does not advertise attachment v1", [], next)
          | .upload =>
            match s.file with
            | some file => if bodyText r == some file.id then
                ({ s with pending := none, uploadedId := file.id, status := "Uploaded", unknownOutcome := false }, [], next)
              else (failure s "Invalid upload receipt; remote outcome unknown" true, [], next)
            | none => (failure s "Missing attachment identity" true, [], next)
          | .download =>
            let mime := ((r.headers.find? (fun p => p.1.toLower == "content-type")).map Prod.snd).getD "application/octet-stream"
            let name := ((r.headers.find? (fun p => p.1.toLower == "x-harbor-filename")).map Prod.snd).bind fun raw => do
              String.fromUTF8? (← decodeBase64 raw)
            match decodeBase64 r.bodyBase64 with
            | none => (failure s "Invalid downloaded binary", [], next)
            | some bytes => if bytes.size > Harbor.Contract.AttachmentsV1.maxBytes then (failure s "Download too large", [], next) else
                ({ s with pending := none, downloaded := some ⟨s.downloadId, name.getD "attachment", mime, r.bodyBase64, ""⟩, status := "Downloaded" }, [], next)
          | .hostProbe => (s, [], next)

/-- A cancelled transfer clears the pending identity before a late completion. -/
theorem cancel_retires (s : State) (n : Nat) : (step s .cancel n).1.pending = none := by
  simp [step, failure]
end Harbor.AttachmentTransfer
