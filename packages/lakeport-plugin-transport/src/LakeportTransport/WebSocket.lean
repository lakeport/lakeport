import LakeportTransport
import LakeportTransport.Binary
import LakeportJson.Codec
/-!
# `LakeportTransport.WebSocket` — Versioned WebSocket v2 + Connection Header Normalization & Reconnect

Provides a typed plugin WebSocket v2 facade (`ws.capabilities.v2`, `ws.events.v2`, `ws.connect.v2`,
`ws.send.v2`, `ws.close.v2`), RFC 9110 / RFC 6455 `Connection` header normalization (specifically
addressing Apple `URLSessionWebSocketTask` / proxy multi-token `Connection: keep-alive, Upgrade`
and mixed-case header normalization), and a bounded exponential-backoff reconnect state machine.
-/
namespace LakeportTransport.WebSocket
open LakeportEffects LakeportJson

/-- Trim leading and trailing ASCII HTTP OWS/whitespace (`' '`, `'\t'`, `'\r'`, `'\n'`). -/
def isAsciiWs (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\r' || c == '\n'

def asciiLowerChar (c : Char) : Char :=
  if 'A' ≤ c && c ≤ 'Z' then Char.ofNat (c.toNat + 32) else c

def trimWsChars (cs : List Char) : List Char :=
  ((cs.dropWhile isAsciiWs).reverse.dropWhile isAsciiWs).reverse

def normalizeTokenChars (cs : List Char) : String :=
  String.ofList ((trimWsChars cs).map asciiLowerChar)

def splitCommaChars (cs : List Char) : List (List Char) :=
  let rec go (rest acc : List Char) (out : List (List Char)) : List (List Char) :=
    match rest with
    | [] => (acc.reverse :: out).reverse
    | c :: more =>
        if c == ',' then go more [] (acc.reverse :: out)
        else go more (c :: acc) out
  go cs [] []

/-- Split an HTTP `Connection` header value into normalized lowercase RFC 9110 tokens. -/
def normalizeConnectionTokens (raw : String) : List String :=
  (splitCommaChars raw.toList).filterMap fun part =>
    let tok := normalizeTokenChars part
    if tok.isEmpty then none else some tok

/-- Canonical serialized `Connection` header value (comma-space separated, deduplicated). -/
def normalizeConnectionHeader (raw : String) : String :=
  let toks := (normalizeConnectionTokens raw).eraseDups
  String.intercalate ", " toks

/-- RFC 6455 §4.2.2 check: `Connection` header contains the `upgrade` token (case-insensitive,
supporting multi-token values like `"keep-alive, Upgrade"`). -/
def hasUpgradeToken (raw : String) : Bool :=
  (normalizeConnectionTokens raw).contains "upgrade"

/-- Sanitize custom caller headers for Apple `URLRequest` / `URLSessionWebSocketTask`:
strips hop-by-hop `Connection`, `Upgrade`, `Sec-WebSocket-*`, `Host`, and `Content-Length`
headers so CFNetwork never emits duplicate/conflicting upgrade headers, while preserving
normalized application headers (e.g. `Authorization`, `Origin`, `Cookie`, custom `X-*`). -/
def sanitizeWebSocketHeaders (headers : List (String × String)) : List (String × String) :=
  headers.filter fun (k, _) =>
    let lk := normalizeTokenChars k.toList
    !["connection", "upgrade", "keep-alive", "proxy-connection", "transfer-encoding",
      "host", "content-length", "sec-websocket-key", "sec-websocket-version",
      "sec-websocket-extensions", "sec-websocket-accept"].contains lk

theorem upgrade_token_multi : hasUpgradeToken "keep-alive, Upgrade" = true := by decide
theorem upgrade_token_mixed_case : hasUpgradeToken "  KEEP-ALIVE ,  uPgRaDe , close " = true := by decide
theorem upgrade_token_absent : hasUpgradeToken "keep-alive, close" = false := by decide
theorem normalize_connection_canonical :
    normalizeConnectionHeader "  Keep-Alive , Upgrade, keep-alive " = "keep-alive, upgrade" := by decide
theorem sanitize_strips_connection :
    sanitizeWebSocketHeaders [("Connection", "keep-alive, Upgrade"), ("X-Client", "lakeport")] =
      [("X-Client", "lakeport")] := by decide

structure ConnectRequest where
  id : String
  url : String
  protocols : List String := []
  headers : List (String × String) := []
  connectTimeoutMs : Nat := 15000
  heartbeatMs : Nat := 30000
  deriving Repr, DecidableEq, Inhabited

def ConnectRequest.valid (r : ConnectRequest) : Bool :=
  !r.id.isEmpty && r.id.length ≤ 64 &&
  ((r.url.startsWith "wss://" && r.url.length > 6) || (r.url.startsWith "ws://" && r.url.length > 5)) &&
  r.connectTimeoutMs > 0 && r.connectTimeoutMs ≤ 120000 &&
  r.protocols.length ≤ 16 && r.headers.length ≤ 64

inductive Frame where
  | text (payload : String)
  | binary (payload : ByteArray)
  deriving Inhabited

structure SendRequest where
  id : String
  frame : Frame
  deriving Inhabited

structure CloseRequest where
  id : String
  code : Nat := 1000
  reason : String := ""
  deriving Repr, DecidableEq, Inhabited

inductive Event where
  | opened (id : String) (protocol : String)
  | textMessage (id : String) (text : String)
  | binaryMessage (id : String) (data : ByteArray)
  | closed (id : String) (code : Nat) (reason : String)
  | error (id : String) (message : String)
  deriving Inhabited

def capabilitiesMethod : PluginMethod Unit String :=
  ⟨pluginId, "ws.capabilities.v2", fun _ => "", some⟩

def connectMethod : PluginMethod ConnectRequest Bool :=
  ⟨pluginId, "ws.connect.v2",
   fun r => (Json.mkObj [
     ("id", toJson r.id),
     ("url", toJson r.url),
     ("protocols", Json.arr (r.protocols.map toJson).toArray),
     ("headers", Json.arr ((sanitizeWebSocketHeaders r.headers).map fun (k, v) => Json.arr #[toJson k, toJson v]).toArray),
     ("connectTimeoutMs", toJson r.connectTimeoutMs),
     ("heartbeatMs", toJson r.heartbeatMs)
   ]).compress,
   fun s => if s == "1" || s == "true" then some true else if s == "0" || s == "false" then some false else none⟩

def sendMethod : PluginMethod SendRequest Bool :=
  ⟨pluginId, "ws.send.v2",
   fun r => match r.frame with
     | .text t => (Json.mkObj [("id", toJson r.id), ("kind", toJson "text"), ("data", toJson t)]).compress
     | .binary b => (Json.mkObj [("id", toJson r.id), ("kind", toJson "binary"), ("dataBase64", toJson (encodeBase64 b))]).compress,
   fun s => if s == "1" || s == "true" then some true else if s == "0" || s == "false" then some false else none⟩

def closeMethod : PluginMethod CloseRequest Bool :=
  ⟨pluginId, "ws.close.v2",
   fun r => (Json.mkObj [("id", toJson r.id), ("code", toJson r.code), ("reason", toJson r.reason)]).compress,
   fun s => if s == "1" || s == "true" then some true else if s == "0" || s == "false" then some false else none⟩

def decodeEvent (raw : String) : Option Event := do
  let j ← (Json.parse raw).toOption
  let id ← (j.getObjValAs? String "id").toOption
  let kind ← (j.getObjValAs? String "type").toOption
  match kind with
  | "open" => some (.opened id ((j.getObjValAs? String "protocol").toOption.getD ""))
  | "text" => some (.textMessage id (← (j.getObjValAs? String "data").toOption))
  | "binary" =>
      let b64 ← (j.getObjValAs? String "dataBase64").toOption
      some (.binaryMessage id (← decodeBase64 b64))
  | "close" =>
      let code := (j.getObjValAs? Nat "code").toOption.getD 1006
      let reason := (j.getObjValAs? String "reason").toOption.getD ""
      some (.closed id code reason)
  | "error" =>
      some (.error id ((j.getObjValAs? String "message").toOption.getD "websocket error"))
  | _ => none

def eventsStream : PluginStream Unit Event :=
  ⟨pluginId, "ws.events.v2", fun _ => "{}", decodeEvent⟩

/-- App-owned bounded exponential-backoff reconnect policy. -/
structure ReconnectPolicy where
  initialDelayMs : Nat := 500
  maxDelayMs : Nat := 30000
  maxAttempts : Nat := 10
  deriving Repr, DecidableEq, Inhabited

def ReconnectPolicy.delayForAttempt (p : ReconnectPolicy) (attempt : Nat) : Nat :=
  let shift := min attempt 16
  min p.maxDelayMs (p.initialDelayMs * (2 ^ shift))

theorem reconnect_delay_bounded (p : ReconnectPolicy) (attempt : Nat) :
    p.delayForAttempt attempt ≤ p.maxDelayMs := by
  simp [ReconnectPolicy.delayForAttempt, Nat.min_le_left]

structure ReconnectState where
  policy : ReconnectPolicy := {}
  attempts : Nat := 0
  closedByApp : Bool := false
  deriving Repr, DecidableEq, Inhabited

def ReconnectState.onOpen (s : ReconnectState) : ReconnectState :=
  { s with attempts := 0 }

def ReconnectState.onAppClose (s : ReconnectState) : ReconnectState :=
  { s with closedByApp := true }

def ReconnectState.onDisconnect (s : ReconnectState) (closeCode : Nat) : Option (Nat × ReconnectState) :=
  if s.closedByApp || closeCode == 1000 || s.attempts ≥ s.policy.maxAttempts then none
  else
    let delay := s.policy.delayForAttempt s.attempts
    some (delay, { s with attempts := s.attempts + 1 })

theorem app_close_never_reconnects (s : ReconnectState) (code : Nat) :
    (s.onAppClose).onDisconnect code = none := by
  simp [ReconnectState.onAppClose, ReconnectState.onDisconnect]

theorem normal_close_1000_no_reconnect (s : ReconnectState) :
    s.onDisconnect 1000 = none := by
  simp [ReconnectState.onDisconnect]

def admits (cap : String) : Bool := cap == "ws.v2"

def admittedConnect (cap : String) (g : EffectIdGen) (r : ConnectRequest) :
    Except PluginError (EffectReq × EffectIdGen) :=
  if !r.valid then .error ⟨.invalidArgs, "invalid ws.v2 connect request"⟩
  else if !admits cap then .error ⟨.unavailable, "ws.v2 capability not negotiated"⟩
  else .ok (connectMethod.invoke g r)

end LakeportTransport.WebSocket
