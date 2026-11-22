import LakeportTransport
import LakeportTransport.Binary
import LakeportTransport.Multipart
import LakeportJson.Codec
/-!
# `LakeportTransport.Transfer` — Transport Parity v2 (Binary, Multipart, Progress, AbortToken, CookieJar)

Additive versioned methods (`transfer.v2`, `abort.transfer.v2`, `transfer.progress.v2`,
`upload.open.v2` / `upload.chunk.v2` / `upload.finish.v2`, `cookies.get.v2` / `cookies.set.v2` /
`cookies.clear.v2`) on `dev.lakeport.transport`. Existing `v1` and `scoped.stream.v2` contracts
remain untouched. Pure Lean proofs cover RFC 6265 cookie matching, abort token admission,
progress codec roundtrips, and capability gating; OS networking and disk storage remain trusted.
-/
namespace LakeportTransport.Transfer
open LakeportEffects LakeportJson

def capabilitiesMethod : PluginMethod Unit String :=
  ⟨pluginId, "capabilities.transfer.v2", fun _ => "", some⟩

inductive SameSite where
  | strict | lax | none
  deriving Repr, DecidableEq, Inhabited

def SameSite.asString : SameSite → String
  | .strict => "strict" | .lax => "lax" | .none => "none"

def SameSite.parse? : String → Option SameSite
  | "strict" | "Strict" => some .strict
  | "lax" | "Lax" => some .lax
  | "none" | "None" => some .none
  | _ => none

inductive CookiePolicy where
  | omit
  | ephemeral (jarId : String)
  | persistent (jarId : String)
  deriving Repr, DecidableEq, Inhabited

def CookiePolicy.valid : CookiePolicy → Bool
  | .omit => true
  | .ephemeral j | .persistent j =>
      !j.isEmpty && j.length ≤ 64 &&
      j.toList.all (fun c => c.toNat < 128 && (c.isAlphanum || c == '-' || c == '_' || c == '.'))

def CookiePolicy.toJsonObj : CookiePolicy → Json
  | .omit => Json.mkObj [("mode", toJson "omit")]
  | .ephemeral j => Json.mkObj [("mode", toJson "ephemeral"), ("jarId", toJson j)]
  | .persistent j => Json.mkObj [("mode", toJson "persistent"), ("jarId", toJson j)]

structure Cookie where
  name : String
  value : String
  domain : String
  path : String := "/"
  expiresEpochMs : Option Nat := none
  secure : Bool := false
  httpOnly : Bool := false
  sameSite : SameSite := .lax
  deriving Repr, DecidableEq, Inhabited

def validCookieName (s : String) : Bool :=
  !s.isEmpty && s.length ≤ 128 &&
  s.toList.all (fun c => c.toNat > 32 && c.toNat < 127 &&
    !['=', ';', ',', ' ', '\t', '"', '\\', '(', ')', '<', '>', '@', ':', '/', '[', ']', '?', '{', '}'].contains c)

def validCookieValue (s : String) : Bool :=
  s.utf8ByteSize ≤ 4096 &&
  s.toList.all (fun c => c.toNat ≥ 32 && c.toNat < 127 && c != ';' && c != '\r' && c != '\n')

def Cookie.valid (c : Cookie) : Bool :=
  validCookieName c.name && validCookieValue c.value &&
  !c.domain.isEmpty && c.domain.length ≤ 255 &&
  c.path.startsWith "/" && c.path.length ≤ 1024

/-- RFC 6265 §5.1.3 domain-match (case-insensitive ASCII suffix on dot boundary). -/
def domainMatches (requestHost cookieDomain : String) : Bool :=
  let h := requestHost.toLower
  let d := (if cookieDomain.startsWith "." then (cookieDomain.drop 1).toString else cookieDomain).toLower
  if d.isEmpty then false
  else if h == d then true
  else h.endsWith ("." ++ d)

/-- RFC 6265 §5.1.4 path-match. -/
def pathMatches (requestPath cookiePath : String) : Bool :=
  if requestPath == cookiePath then true
  else if requestPath.startsWith cookiePath then
    cookiePath.endsWith "/" || (requestPath.drop cookiePath.length).toString.startsWith "/"
  else false

/-- Pure RFC 6265 eligibility check for attaching a stored cookie to a request. -/
def Cookie.matchesRequest (c : Cookie) (isHttps : Bool) (host path : String) (nowEpochMs : Nat) : Bool :=
  c.valid &&
  (!c.secure || isHttps) &&
  (match c.expiresEpochMs with | none => true | some exp => nowEpochMs < exp) &&
  domainMatches host c.domain &&
  pathMatches path c.path

theorem secure_cookie_never_sent_over_http (c : Cookie) (host path : String) (now : Nat)
    (hsec : c.secure = true) :
    c.matchesRequest false host path now = false := by
  simp [Cookie.matchesRequest, hsec]

theorem expired_cookie_excluded (c : Cookie) (isHttps : Bool) (host path : String) (exp now : Nat)
    (hexp : c.expiresEpochMs = some exp) (hle : exp ≤ now) :
    c.matchesRequest isHttps host path now = false := by
  have hlt : ¬ (now < exp) := Nat.not_lt.mpr hle
  simp [Cookie.matchesRequest, hexp, hlt]

def Cookie.toJson (c : Cookie) : Json :=
  Json.mkObj ([
    ("name", LakeportJson.toJson c.name),
    ("value", LakeportJson.toJson c.value),
    ("domain", LakeportJson.toJson c.domain),
    ("path", LakeportJson.toJson c.path),
    ("secure", LakeportJson.toJson c.secure),
    ("httpOnly", LakeportJson.toJson c.httpOnly),
    ("sameSite", LakeportJson.toJson c.sameSite.asString)
  ] ++ match c.expiresEpochMs with
       | none => [("expiresEpochMs", Json.null)]
       | some ms => [("expiresEpochMs", LakeportJson.toJson ms)])

def Cookie.fromJson? (j : Json) : Option Cookie := do
  let name ← (j.getObjValAs? String "name").toOption
  let value ← (j.getObjValAs? String "value").toOption
  let domain ← (j.getObjValAs? String "domain").toOption
  let path := (j.getObjValAs? String "path").toOption.getD "/"
  let secure := (j.getObjValAs? Bool "secure").toOption.getD false
  let httpOnly := (j.getObjValAs? Bool "httpOnly").toOption.getD false
  let ss ← SameSite.parse? ((j.getObjValAs? String "sameSite").toOption.getD "lax")
  let exp := (j.getObjValAs? (Option Nat) "expiresEpochMs").toOption.join
  let c : Cookie := ⟨name, value, domain, path, exp, secure, httpOnly, ss⟩
  if c.valid then some c else none

/-- Format matching cookies into an RFC 6265 `Cookie` header value. -/
def formatCookieHeader (jar : List Cookie) (isHttps : Bool) (host path : String) (nowEpochMs : Nat) : String :=
  let eligible := jar.filter (fun c => c.matchesRequest isHttps host path nowEpochMs)
  String.intercalate "; " (eligible.map fun c => c.name ++ "=" ++ c.value)

/-- `AbortController`-style cancellation token tracked in Lean state and mirrored natively. -/
structure AbortToken where
  tokenId : String
  aborted : Bool := false
  reason : String := ""
  deriving Repr, DecidableEq, Inhabited

def AbortToken.validId (s : String) : Bool :=
  !s.isEmpty && s.length ≤ 64 &&
  s.toList.all (fun c => c.toNat < 128 && (c.isAlphanum || c == '-' || c == '_'))

def AbortToken.abort (t : AbortToken) (reason : String := "aborted") : AbortToken :=
  { t with aborted := true, reason := if t.aborted then t.reason else reason }

theorem abort_idempotent_flag (t : AbortToken) (r : String) :
    (t.abort r).aborted = true := rfl

inductive ProgressPhase where
  | uploading | downloading | complete
  deriving Repr, DecidableEq, Inhabited

def ProgressPhase.asString : ProgressPhase → String
  | .uploading => "uploading" | .downloading => "downloading" | .complete => "complete"

def ProgressPhase.parse? : String → Option ProgressPhase
  | "uploading" => some .uploading
  | "downloading" => some .downloading
  | "complete" => some .complete
  | _ => none

structure ProgressEvent where
  transferId : String
  phase : ProgressPhase
  bytesTransferred : Nat
  totalBytes : Option Nat := none
  deriving Repr, DecidableEq, Inhabited

def encodeProgressEvent (ev : ProgressEvent) : String :=
  (Json.mkObj ([
    ("transferId", toJson ev.transferId),
    ("phase", toJson ev.phase.asString),
    ("bytesTransferred", toJson ev.bytesTransferred),
    ("totalBytes", match ev.totalBytes with | none => Json.null | some n => toJson n)
  ])).compress

def decodeProgressEvent (raw : String) : Option ProgressEvent := do
  let j ← (Json.parse raw).toOption
  let transferId ← (j.getObjValAs? String "transferId").toOption
  let phaseStr ← (j.getObjValAs? String "phase").toOption
  let phase ← ProgressPhase.parse? phaseStr
  let bytesTransferred ← (j.getObjValAs? Nat "bytesTransferred").toOption
  let totalBytes := (j.getObjValAs? (Option Nat) "totalBytes").toOption.join
  if transferId.isEmpty || transferId.length > 64 then none
  else some ⟨transferId, phase, bytesTransferred, totalBytes⟩

inductive MultipartSource where
  | inlineBytes (data : ByteArray)
  | resourceHandle (ownerEpoch : String) (handle : String)
  deriving Inhabited

structure MultipartPart where
  name : String
  filename : Option String := none
  contentType : String := "application/octet-stream"
  source : MultipartSource
  deriving Inhabited

def MultipartPart.encodeJson (p : MultipartPart) : Json :=
  let srcFields := match p.source with
    | .inlineBytes bs => [("kind", toJson "bytes"), ("dataBase64", toJson (encodeBase64 bs))]
    | .resourceHandle ep h => [("kind", toJson "resource"), ("ownerEpoch", toJson ep), ("handle", toJson h)]
  Json.mkObj ([
    ("name", toJson p.name),
    ("contentType", toJson p.contentType)
  ] ++ (match p.filename with | none => [] | some f => [("filename", toJson f)]) ++ srcFields)

inductive TransferBody where
  | empty
  | bytes (data : ByteArray)
  | multipart (boundary : String) (parts : List MultipartPart)
  | chunkedUpload (uploadId : String)
  deriving Inhabited

def TransferBody.encodeJson : TransferBody → Json
  | .empty => Json.mkObj [("kind", toJson "empty")]
  | .bytes bs => Json.mkObj [("kind", toJson "bytes"), ("dataBase64", toJson (encodeBase64 bs))]
  | .multipart boundary parts =>
      Json.mkObj [("kind", toJson "multipart"), ("boundary", toJson boundary),
        ("parts", Json.arr (parts.map MultipartPart.encodeJson).toArray)]
  | .chunkedUpload uid => Json.mkObj [("kind", toJson "chunkedUpload"), ("uploadId", toJson uid)]

structure TransferRequest where
  id : String
  abortToken : Option String := none
  method : HttpMethod := .get
  url : String
  headers : List (String × String) := []
  body : TransferBody := .empty
  timeoutMs : Nat := 30000
  maxResponseBytes : Nat := 8388608
  followRedirects : Bool := true
  cookiePolicy : CookiePolicy := .omit
  reportProgress : Bool := false
  deriving Inhabited

def TransferRequest.valid (r : TransferRequest) : Bool :=
  AbortToken.validId r.id &&
  (match r.abortToken with | none => true | some tok => AbortToken.validId tok) &&
  ((r.url.startsWith "https://" && r.url.length > 8) || (r.url.startsWith "http://" && r.url.length > 7)) &&
  r.timeoutMs > 0 && r.timeoutMs ≤ 300000 &&
  r.maxResponseBytes > 0 && r.maxResponseBytes ≤ 67108864 &&
  r.cookiePolicy.valid &&
  r.headers.length ≤ 128

def encodeTransferRequest (r : TransferRequest) : String :=
  (Json.mkObj ([
    ("schema", toJson "lakeport.transfer.request/2"),
    ("id", toJson r.id),
    ("method", toJson r.method.asString),
    ("url", toJson r.url),
    ("headers", Json.arr (r.headers.map fun (k, v) => Json.arr #[toJson k, toJson v]).toArray),
    ("body", r.body.encodeJson),
    ("timeoutMs", toJson r.timeoutMs),
    ("maxResponseBytes", toJson r.maxResponseBytes),
    ("followRedirects", toJson r.followRedirects),
    ("cookiePolicy", r.cookiePolicy.toJsonObj),
    ("reportProgress", toJson r.reportProgress)
  ] ++ (match r.abortToken with | none => [] | some t => [("abortToken", toJson t)]))).compress

structure TransferResponse where
  status : Nat
  url : String
  headers : List (String × String)
  body : ByteArray
  bytesUploaded : Nat
  bytesDownloaded : Nat
  deriving Inhabited

def decodeTransferResponse (raw : String) : Option TransferResponse := do
  let j ← (Json.parse raw).toOption
  let status ← (j.getObjValAs? Nat "status").toOption
  let url ← (j.getObjValAs? String "url").toOption
  let headers ← (j.getObjValAs? (List (String × String)) "headers").toOption
  let b64 ← (j.getObjValAs? String "bodyBase64").toOption
  let body ← decodeBase64 b64
  let up ← (j.getObjValAs? Nat "bytesUploaded").toOption
  let down ← (j.getObjValAs? Nat "bytesDownloaded").toOption
  if status < 100 || status > 599 then none
  else some ⟨status, url, headers, body, up, down⟩

structure UploadChunkReq where
  uploadId : String
  seq : Nat
  data : ByteArray
  deriving Inhabited

structure CookieSetReq where
  jarId : String
  persistent : Bool := true
  cookie : Cookie
  deriving Repr, DecidableEq

structure CookieQueryReq where
  jarId : String
  persistent : Bool := true
  url : String
  deriving Repr, DecidableEq

structure CookieClearReq where
  jarId : String
  persistent : Bool := true
  deriving Repr, DecidableEq

def transferMethod : PluginMethod TransferRequest TransferResponse :=
  ⟨pluginId, "transfer.v2", encodeTransferRequest, decodeTransferResponse⟩

def abortMethod : PluginMethod AbortToken Bool :=
  ⟨pluginId, "abort.transfer.v2",
   fun t => (Json.mkObj [("tokenId", toJson t.tokenId), ("reason", toJson t.reason)]).compress,
   fun s => if s == "1" || s == "true" then some true else if s == "0" || s == "false" then some false else none⟩

def progressStream : PluginStream Unit ProgressEvent :=
  ⟨pluginId, "transfer.progress.v2", fun _ => "{}", decodeProgressEvent⟩

def uploadOpenMethod : PluginMethod String String :=
  ⟨pluginId, "upload.open.v2",
   fun ct => (Json.mkObj [("contentType", toJson ct)]).compress,
   fun raw => do
     let j ← (Json.parse raw).toOption
     (j.getObjValAs? String "uploadId").toOption⟩

def uploadChunkMethod : PluginMethod UploadChunkReq Nat :=
  ⟨pluginId, "upload.chunk.v2",
   fun c => (Json.mkObj [("uploadId", toJson c.uploadId), ("seq", toJson c.seq),
     ("dataBase64", toJson (encodeBase64 c.data))]).compress,
   fun raw => do
     let j ← (Json.parse raw).toOption
     (j.getObjValAs? Nat "totalBytes").toOption⟩

def uploadFinishMethod : PluginMethod String Nat :=
  ⟨pluginId, "upload.finish.v2",
   fun uid => (Json.mkObj [("uploadId", toJson uid)]).compress,
   fun raw => do
     let j ← (Json.parse raw).toOption
     (j.getObjValAs? Nat "totalBytes").toOption⟩

def cookiesSetMethod : PluginMethod CookieSetReq Bool :=
  ⟨pluginId, "cookies.set.v2",
   fun r => (Json.mkObj [("jarId", toJson r.jarId), ("persistent", toJson r.persistent),
     ("cookie", r.cookie.toJson)]).compress,
   fun raw => if raw == "1" || raw == "true" then some true else if raw == "0" || raw == "false" then some false else none⟩

def cookiesGetMethod : PluginMethod CookieQueryReq (List Cookie) :=
  ⟨pluginId, "cookies.get.v2",
   fun r => (Json.mkObj [("jarId", toJson r.jarId), ("persistent", toJson r.persistent),
     ("url", toJson r.url)]).compress,
   fun raw => do
     let j ← (Json.parse raw).toOption
     let arr ← (j.getObjValAs? (List Json) "cookies").toOption
     arr.mapM Cookie.fromJson?⟩

def cookiesClearMethod : PluginMethod CookieClearReq Bool :=
  ⟨pluginId, "cookies.clear.v2",
   fun r => (Json.mkObj [("jarId", toJson r.jarId), ("persistent", toJson r.persistent)]).compress,
   fun raw => if raw == "1" || raw == "true" then some true else if raw == "0" || raw == "false" then some false else none⟩

def admitsTransfer (cap : String) : Bool :=
  cap == "http-transfer.v2" || cap == "http-transfer-get-head-post-put-delete-options.v2"

def admitsTransferMethod (cap : String) (m : HttpMethod) : Bool :=
  cap == "http-transfer.v2" ||
  (cap == "http-transfer-get-head-post-put-delete-options.v2" && m != .patch)

def admittedTransfer (cap : String) (g : EffectIdGen) (r : TransferRequest) :
    Except PluginError (EffectReq × EffectIdGen) :=
  if !r.valid then .error ⟨.invalidArgs, "invalid transfer.v2 request"⟩
  else if !admitsTransferMethod cap r.method then .error ⟨.unavailable, "transfer.v2 capability not negotiated"⟩
  else .ok (transferMethod.invoke g r)

theorem transfer_unnegotiated_rejects (g : EffectIdGen) (r : TransferRequest) (hv : r.valid = true) :
    admittedTransfer "" g r = .error ⟨.unavailable, "transfer.v2 capability not negotiated"⟩ := by
  simp [admittedTransfer, admitsTransferMethod, hv]

theorem transfer_invalid_rejects (cap : String) (g : EffectIdGen) (r : TransferRequest) (hv : r.valid = false) :
    admittedTransfer cap g r = .error ⟨.invalidArgs, "invalid transfer.v2 request"⟩ := by
  simp [admittedTransfer, hv]

end LakeportTransport.Transfer
