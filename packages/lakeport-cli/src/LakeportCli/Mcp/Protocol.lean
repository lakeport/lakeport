import Lean.Data.Json
import LakeportCli.Types

/-!
# `LakeportCli.Mcp.Protocol` — MCP JSON-RPC 2.0 Wire & Schema Layer

Implements Model Context Protocol (MCP `2025-03-26` Streamable HTTP & `2024-11-05` stdio/HTTP)
JSON-RPC 2.0 request/notification/batch parsing, protocol version negotiation, tool/resource
descriptors, and structured `CallToolResult` envelopes.
-/
namespace LakeportCli.Mcp.Protocol

def defaultProtocolVersion : String := "2025-03-26"

def supportedProtocolVersions : Array String := #[
  "2025-06-18",
  "2025-03-26",
  "2024-11-05"
]

def serverVersion : String := "1.0.0"

/-- Negotiate MCP protocol version against client's requested `protocolVersion`. -/
def negotiateProtocolVersion (paramsOpt : Option Lean.Json) : String :=
  match paramsOpt with
  | some p =>
    match (p.getObjValAs? String "protocolVersion").toOption with
    | some requested =>
      if supportedProtocolVersions.contains requested then requested else defaultProtocolVersion
    | none => defaultProtocolVersion
  | none => defaultProtocolVersion

/-! ## JSON-RPC 2.0 Error Codes & Constructors -/

def errParseError : Int := -32700
def errInvalidRequest : Int := -32600
def errMethodNotFound : Int := -32601
def errInvalidParams : Int := -32602
def errInternalError : Int := -32603

structure RpcError where
  code : Int
  message : String
  data : Option Lean.Json := none
  deriving Inhabited

def mkRpcResult (idVal : Lean.Json) (result : Lean.Json) : Lean.Json :=
  Lean.Json.mkObj [
    ("jsonrpc", .str "2.0"),
    ("id", idVal),
    ("result", result)
  ]

def mkRpcError (idVal : Lean.Json) (err : RpcError) : Lean.Json :=
  let errFields : List (String × Lean.Json) :=
    [("code", Lean.toJson err.code), ("message", .str err.message)] ++
    (match err.data with | some d => [("data", d)] | none => [])
  Lean.Json.mkObj [
    ("jsonrpc", .str "2.0"),
    ("id", idVal),
    ("error", Lean.Json.mkObj errFields)
  ]

/-! ## MCP Tool, Resource, and Initialize Schemas -/

structure ToolDef where
  name : String
  title : Option String := none
  description : String
  inputSchema : Lean.Json
  readOnlyHint : Bool := true
  idempotentHint : Bool := true
  openWorldHint : Bool := false
  deriving Inhabited

namespace ToolDef

def toJson (t : ToolDef) : Lean.Json :=
  let base : List (String × Lean.Json) :=
    [("name", .str t.name)] ++
    (match t.title with | some ttl => [("title", .str ttl)] | none => []) ++
    [
      ("description", .str t.description),
      ("inputSchema", t.inputSchema),
      ("annotations", Lean.Json.mkObj [
        ("readOnlyHint", .bool t.readOnlyHint),
        ("destructiveHint", .bool false),
        ("idempotentHint", .bool t.idempotentHint),
        ("openWorldHint", .bool t.openWorldHint)
      ])
    ]
  Lean.Json.mkObj base

end ToolDef

structure ResourceDef where
  uri : String
  name : String
  description : String
  mimeType : String := "application/json"
  deriving Inhabited

namespace ResourceDef

def toJson (r : ResourceDef) : Lean.Json :=
  Lean.Json.mkObj [
    ("uri", .str r.uri),
    ("name", .str r.name),
    ("description", .str r.description),
    ("mimeType", .str r.mimeType)
  ]

end ResourceDef

/-- Construct a JSON Schema object type with typed properties and optional required array. -/
def mkObjectSchema (props : List (String × Lean.Json)) (required : Array String := #[])
    (additionalProps : Bool := false) : Lean.Json :=
  let base : List (String × Lean.Json) :=
    [
      ("type", .str "object"),
      ("properties", Lean.Json.mkObj props),
      ("additionalProperties", .bool additionalProps)
    ] ++
    (if required.isEmpty then [] else [("required", .arr (required.map .str))])
  Lean.Json.mkObj base

def propString (desc : String) (enumVals : Array String := #[]) : Lean.Json :=
  Lean.Json.mkObj (
    [("type", .str "string"), ("description", .str desc)] ++
    (if enumVals.isEmpty then [] else [("enum", .arr (enumVals.map .str))])
  )

def propInteger (desc : String) : Lean.Json :=
  Lean.Json.mkObj [("type", .str "integer"), ("description", .str desc)]

def propBoolean (desc : String) : Lean.Json :=
  Lean.Json.mkObj [("type", .str "boolean"), ("description", .str desc)]

def propStringArray (desc : String) : Lean.Json :=
  Lean.Json.mkObj [
    ("type", .str "array"),
    ("items", Lean.Json.mkObj [("type", .str "string")]),
    ("description", .str desc)
  ]

def propIntArray (desc : String) : Lean.Json :=
  Lean.Json.mkObj [
    ("type", .str "array"),
    ("items", Lean.Json.mkObj [("type", .str "integer")]),
    ("description", .str desc)
  ]

def propAnyObject (desc : String) : Lean.Json :=
  Lean.Json.mkObj [
    ("type", .str "object"),
    ("description", .str desc),
    ("additionalProperties", .bool true)
  ]

/-- Build standard MCP `initialize` result payload. -/
def mkInitializeResult (serverName : String) (instructions : String)
    (paramsOpt : Option Lean.Json) (hasResources : Bool := true) : Lean.Json :=
  let pv := negotiateProtocolVersion paramsOpt
  let caps : List (String × Lean.Json) :=
    [("tools", Lean.Json.mkObj [("listChanged", .bool false)])] ++
    (if hasResources then
      [("resources", Lean.Json.mkObj [("subscribe", .bool false), ("listChanged", .bool false)])]
    else [])
  Lean.Json.mkObj [
    ("protocolVersion", .str pv),
    ("capabilities", Lean.Json.mkObj caps),
    ("serverInfo", Lean.Json.mkObj [
      ("name", .str serverName),
      ("version", .str serverVersion)
    ]),
    ("instructions", .str instructions)
  ]

/-- Build standard MCP `CallToolResult` with both text `content` (2024-11-05 + 2025-03-26)
    and `structuredContent` (2025-03-26+). -/
def mkToolResult (payload : Lean.Json) (isError : Bool := false) : Lean.Json :=
  let text := payload.pretty 2
  Lean.Json.mkObj [
    ("content", .arr #[
      Lean.Json.mkObj [
        ("type", .str "text"),
        ("text", .str text)
      ]
    ]),
    ("structuredContent", payload),
    ("isError", .bool isError)
  ]

/-- Build standard MCP `ReadResourceResult`. -/
def mkResourceReadResult (uri : String) (mimeType : String) (text : String) : Lean.Json :=
  Lean.Json.mkObj [
    ("contents", .arr #[
      Lean.Json.mkObj [
        ("uri", .str uri),
        ("mimeType", .str mimeType),
        ("text", .str text)
      ]
    ])
  ]

/-! ## JSON Argument Helpers -/

def getArgStr? (args : Lean.Json) (key : String) : Option String :=
  match args.getObjVal? key with
  | .ok (.str s) => if (strTrim s).isEmpty then none else some s
  | _ => none

def getArgNat? (args : Lean.Json) (key : String) : Option Nat :=
  match args.getObjValAs? Nat key with
  | .ok n => some n
  | .error _ => none

def getArgBool? (args : Lean.Json) (key : String) : Option Bool :=
  match args.getObjValAs? Bool key with
  | .ok b => some b
  | .error _ => none

def getArgObj (args : Lean.Json) (key : String) : Lean.Json :=
  match args.getObjVal? key with
  | .ok (.obj kvs) => .obj kvs
  | _ => Lean.Json.mkObj []

def getArgStrArray (args : Lean.Json) (key : String) : Array String :=
  match args.getObjVal? key with
  | .ok (.arr xs) =>
    xs.filterMap fun x =>
      match x with
      | .str s => if (strTrim s).isEmpty then none else some (strTrim s)
      | _ => none
  | _ => #[]

/-! ## Single & Batch JSON-RPC 2.0 Dispatcher -/

private def hasField (obj : Lean.Json) (field : String) : Bool :=
  (jsonObjToArray obj).any (fun (k, _) => k == field)

/-- Dispatch a single JSON-RPC 2.0 message object. Returns `none` for notifications (no `"id"` field). -/
def dispatchMessageObj (msg : Lean.Json)
    (handler : String → Option Lean.Json → IO (Except RpcError Lean.Json)) :
    IO (Option Lean.Json) := do
  match msg with
  | .obj _ =>
    let isNotification := !hasField msg "id"
    let idVal : Lean.Json :=
      match msg.getObjVal? "id" with
      | .ok v => v
      | .error _ => .null
    -- JSON-RPC 2.0 responses posted by Streamable HTTP clients have `result` or `error` and no `method`
    if !hasField msg "method" && (hasField msg "result" || hasField msg "error") then
      return none
    let verOk := (msg.getObjValAs? String "jsonrpc").toOption == some "2.0"
    if !verOk then
      if isNotification then return none
      return some (mkRpcError idVal { code := errInvalidRequest, message := "Invalid Request: expected jsonrpc = \"2.0\"" })
    let some method := (msg.getObjValAs? String "method").toOption | do
      if isNotification then return none
      return some (mkRpcError idVal { code := errInvalidRequest, message := "Invalid Request: missing string \"method\"" })
    let paramsOpt : Option Lean.Json :=
      match msg.getObjVal? "params" with
      | .ok .null => none
      | .ok p => some p
      | .error _ => none
    if isNotification then
      -- Notifications (e.g. `notifications/initialized`, `notifications/cancelled`) never emit responses
      try
        let _ ← handler method paramsOpt
      catch _ =>
        pure ()
      return none
    try
      match ← handler method paramsOpt with
      | .ok res => return some (mkRpcResult idVal res)
      | .error rpcErr => return some (mkRpcError idVal rpcErr)
    catch e =>
      return some (mkRpcError idVal { code := errInternalError, message := s!"Internal error: {e}" })
  | _ =>
    return some (mkRpcError .null { code := errInvalidRequest, message := "Invalid Request: message must be a JSON object" })

/-- Dispatch a raw JSON-RPC 2.0 payload string (single object or batch array).
    Returns `none` when all messages in the payload are notifications/responses (HTTP `202 Accepted` / silent on stdio). -/
def dispatchPayload (rawBody : String)
    (handler : String → Option Lean.Json → IO (Except RpcError Lean.Json)) :
    IO (Option Lean.Json) := do
  match Lean.Json.parse rawBody with
  | .error parseErr =>
    return some (mkRpcError .null { code := errParseError, message := s!"Parse error: {parseErr}" })
  | .ok (.arr items) =>
    if items.isEmpty then
      return some (mkRpcError .null { code := errInvalidRequest, message := "Invalid Request: empty JSON-RPC batch" })
    let mut responses : Array Lean.Json := #[]
    for item in items do
      if let some r ← dispatchMessageObj item handler then
        responses := responses.push r
    if responses.isEmpty then
      return none
    return some (.arr responses)
  | .ok obj@(.obj _) =>
    dispatchMessageObj obj handler
  | .ok _ =>
    return some (mkRpcError .null { code := errInvalidRequest, message := "Invalid Request: expected JSON object or batch array" })

end LakeportCli.Mcp.Protocol
