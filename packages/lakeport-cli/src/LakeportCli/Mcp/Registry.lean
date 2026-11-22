import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Project
import LakeportCli.Mcp.Protocol

/-!
# `LakeportCli.Mcp.Registry` — Active Dev Server Registry & Local HTTP MCP Client

Manages zero-config `lakeport dev` discovery descriptors under
`$XDG_CACHE_HOME/lakeport/dev-servers/` (default `~/.cache/lakeport/dev-servers/`),
performs stale-PID pruning via `Ffi.pidAlive`, and provides a Streamable HTTP JSON-RPC client
for `lakeport mcp` (`lakeport_index` and `lakeport_call`).
-/
namespace LakeportCli.Mcp.Registry

structure DevServerEntry where
  pid : UInt32
  port : Nat
  host : String
  bindHost : String := "0.0.0.0"
  mcpEnabled : Bool := true
  mcpUrl : String
  devUrl : String := ""
  projectDir : String
  projectName : String
  logFile : String := ""
  startedAt : String
  registryFile : Option String := none
  deriving Repr, Inhabited, BEq

namespace DevServerEntry

def toJson (e : DevServerEntry) : Lean.Json :=
  Lean.Json.mkObj [
    ("pid", .num e.pid.toNat),
    ("port", .num e.port),
    ("host", .str e.host),
    ("bindHost", .str e.bindHost),
    ("mcpEnabled", .bool e.mcpEnabled),
    ("mcpUrl", if e.mcpEnabled then .str e.mcpUrl else .null),
    ("devUrl", .str (if e.devUrl.isEmpty then s!"http://{e.host}:{e.port}/" else e.devUrl)),
    ("projectDir", .str e.projectDir),
    ("projectName", .str e.projectName),
    ("logFile", if e.logFile.isEmpty then .null else .str e.logFile),
    ("startedAt", .str e.startedAt)
  ]

def fromJson? (j : Lean.Json) (regFile : Option String := none) : Option DevServerEntry := do
  let pidNat ← (j.getObjValAs? Nat "pid").toOption
  let port ← (j.getObjValAs? Nat "port").toOption
  let host ← (j.getObjValAs? String "host").toOption
  let bindHost := (j.getObjValAs? String "bindHost").toOption.getD host
  let mcpEnabled := (j.getObjValAs? Bool "mcpEnabled").toOption.getD true
  let connHost := if host == "0.0.0.0" || host.isEmpty then "127.0.0.1" else host
  let mcpUrl := (j.getObjValAs? String "mcpUrl").toOption.getD
    (if mcpEnabled then s!"http://{connHost}:{port}/_lakeport/mcp" else "")
  let devUrl := (j.getObjValAs? String "devUrl").toOption.getD s!"http://{connHost}:{port}/"
  let projectDir ← (j.getObjValAs? String "projectDir").toOption
  let projectName ← (j.getObjValAs? String "projectName").toOption
  let logFile := (j.getObjValAs? String "logFile").toOption.getD ""
  let startedAt ← (j.getObjValAs? String "startedAt").toOption
  some {
    pid := UInt32.ofNat pidNat
    port
    host
    bindHost
    mcpEnabled
    mcpUrl
    devUrl
    projectDir
    projectName
    logFile
    startedAt
    registryFile := regFile
  }

end DevServerEntry

/-- Resolve disk-backed base cache directory (`$XDG_CACHE_HOME/lakeport` or `~/.cache/lakeport`),
    explicitly rejecting `/dev/shm` per `AGENTS.md`. -/
def getLakeportCacheBase : IO System.FilePath := do
  let cand := Toolchain.cacheHome / "lakeport"
  if cand.toString.startsWith "/dev/shm" then
    throw <| IO.userError s!"Lakeport cache directory ({cand}) must never use /dev/shm"
  pure cand

/-- Resolve active dev-server registry directory (`LAKEPORT_DEV_REGISTRY_DIR` override or
    `<cacheBase>/dev-servers`). -/
def getRegistryDir : IO System.FilePath := do
  let dir ← match (← IO.getEnv "LAKEPORT_DEV_REGISTRY_DIR") with
    | some overrideDir =>
      let t := strTrim overrideDir
      if !t.isEmpty then pure (System.FilePath.mk t)
      else pure ((← getLakeportCacheBase) / "dev-servers")
    | none =>
      pure ((← getLakeportCacheBase) / "dev-servers")
  if dir.toString.startsWith "/dev/shm" then
    throw <| IO.userError s!"LAKEPORT_DEV_REGISTRY_DIR ({dir}) must never use /dev/shm"
  pure dir

/-- Resolve disk-backed dev server logs directory (`LAKEPORT_DEV_LOGS_DIR` override or
    `<cacheBase>/dev-logs`), explicitly rejecting `/dev/shm` per `AGENTS.md`. -/
def getDevLogsDir : IO System.FilePath := do
  let dir ← match (← IO.getEnv "LAKEPORT_DEV_LOGS_DIR") with
    | some overrideDir =>
      let t := strTrim overrideDir
      if !t.isEmpty then pure (System.FilePath.mk t)
      else pure ((← getLakeportCacheBase) / "dev-logs")
    | none =>
      pure ((← getLakeportCacheBase) / "dev-logs")
  if dir.toString.startsWith "/dev/shm" then
    throw <| IO.userError s!"LAKEPORT_DEV_LOGS_DIR ({dir}) must never use /dev/shm"
  IO.FS.createDirAll dir
  pure dir

/-- Normalize a bind host (`"0.0.0.0"` or `""`) to a connectable loopback IPv4 address (`"127.0.0.1"`). -/
def connectableHost (bindHost : String) : String :=
  let h := strTrim bindHost
  if h.isEmpty || h == "0.0.0.0" then "127.0.0.1" else h

/-- Atomically write a dev-server registry descriptor `<registryDir>/<pid>-<port>.json`. -/
def writeRegistryEntry (entry : DevServerEntry) : IO System.FilePath := do
  let regDir ← getRegistryDir
  IO.FS.createDirAll regDir
  let target := regDir / s!"{entry.pid}-{entry.port}.json"
  Toolchain.saveJson target entry.toJson
  pure target

/-- Remove a dev-server registry descriptor on server shutdown (best-effort). -/
def removeRegistryFile (pathOpt : Option System.FilePath) : IO Unit := do
  if let some p := pathOpt then
    try
      if ← p.pathExists then
        IO.FS.removeFile p
    catch _ =>
      pure ()

/-- Scan the dev-server registry directory, pruning stale entries whose PID is no longer alive. -/
def scanActiveServers (pruneStale : Bool := true) : IO (Array DevServerEntry) := do
  let regDir ← getRegistryDir
  if !(← regDir.pathExists) || !(← regDir.isDir) then
    return #[]
  let dirEntries ← try regDir.readDir catch _ => pure #[]
  let mut live : Array DevServerEntry := #[]
  for de in dirEntries do
    let fn := de.fileName
    if !fn.endsWith ".json" || fn.endsWith ".tmp" then
      continue
    let rawOpt ← try some <$> IO.FS.readFile de.path catch _ => pure none
    let some raw := rawOpt | continue
    let parsedOpt := match Lean.Json.parse raw with
      | .ok j => DevServerEntry.fromJson? j (some de.path.toString)
      | .error _ => none
    match parsedOpt with
    | none => continue
    | some entry =>
      let alive ← Ffi.pidAlive entry.pid
      if !alive then
        if pruneStale then
          try IO.FS.removeFile de.path catch _ => pure ()
      else
        live := live.push entry
  return live.qsort fun a b =>
    if a.port != b.port then a.port < b.port else a.pid < b.pid

/-! ## Streamable HTTP MCP Client Helpers -/

structure ParsedHttpUrl where
  host : String
  port : UInt32
  path : String
  fullUrl : String
  deriving Repr, Inhabited

/-- Parse `http://<host>[:<port>][/<path>]` and enforce the bare-metal host exclusion rule. -/
def parseHttpUrl (rawUrl : String) : Except String ParsedHttpUrl := do
  let u := strTrim rawUrl
  if !u.startsWith "http://" then
    throw s!"unsupported MCP URL '{u}' (expected http://<host>:<port>/...)"
  let rest := strDrop u 7
  let (authority, pathPart) := match rest.splitOn "/" with
    | [] => ("", "/_lakeport/mcp")
    | [auth] => (auth, "/")
    | auth :: segs => (auth, "/" ++ "/".intercalate segs)
  if authority.isEmpty then
    throw s!"missing host in URL '{u}'"
  let (host, portNat) ← match authority.splitOn ":" with
    | [h] => pure (h, 80)
    | [h, pStr] =>
      match pStr.toNat? with
      | some p =>
        if p == 0 || p > 65535 then throw s!"port out of range in URL '{u}'"
        else pure (h, p)
      | none => throw s!"invalid port '{pStr}' in URL '{u}'"
    | _ => throw s!"invalid authority '{authority}' in URL '{u}'"
  if host == "10.77.0.1" || host == "ovh-host" || host == "baremetal" then
    throw "bare-metal host access (10.77.0.1 / ovh-host / baremetal) is forbidden by project policy"
  let normHost := if host == "localhost" || host == "0.0.0.0" then "127.0.0.1" else host
  return {
    host := normHost
    port := UInt32.ofNat portNat
    path := if pathPart.isEmpty then "/_lakeport/mcp" else pathPart
    fullUrl := s!"http://{normHost}:{portNat}{pathPart}"
  }

/-- Send a JSON-RPC 2.0 request to a Streamable HTTP MCP endpoint and return the `result` JSON. -/
def callHttpJsonRpc (mcpUrl : String) (method : String) (paramsOpt : Option Lean.Json := none)
    (timeoutMs : UInt32 := 15000) : IO (Except String Lean.Json) := do
  let parsed ← match parseHttpUrl mcpUrl with
    | .ok p => pure p
    | .error e => return .error e
  let reqFields : List (String × Lean.Json) :=
    [("jsonrpc", .str "2.0"), ("id", .num 1), ("method", .str method)] ++
    (match paramsOpt with | some p => [("params", p)] | none => [])
  let body := (Lean.Json.mkObj reqFields).compress
  let hdrs := "Content-Type: application/json\r\nAccept: application/json, text/event-stream"
  let resp : Except String Ffi.HttpResponse ← try
      Except.ok <$> Ffi.httpRequest parsed.host parsed.port "POST" parsed.path hdrs body timeoutMs
    catch e =>
      pure (Except.error e.toString)
  match resp with
  | .error e => return .error s!"HTTP request to {mcpUrl} failed: {e}"
  | .ok httpResp =>
    if httpResp.status != 200 then
      return .error s!"HTTP {httpResp.status} from {mcpUrl}: {strTake httpResp.body 400}"
    -- Handle both `application/json` and SSE `data: {...}` Streamable HTTP responses
    let rawJsonText : String :=
      let trimmed := strTrim httpResp.body
      if trimmed.startsWith "{" then trimmed
      else
        let dataLine := (trimmed.splitOn "\n").findSome? fun ln =>
          let t := strTrim ln
          if t.startsWith "data:" then some (strTrim (strDrop t 5)) else none
        dataLine.getD trimmed
    match Lean.Json.parse rawJsonText with
    | .error pe => return .error s!"invalid JSON-RPC response from {mcpUrl}: {pe}"
    | .ok rpcObj =>
      if let .ok errObj := rpcObj.getObjVal? "error" then
        let code := (errObj.getObjValAs? Int "code").toOption.getD (-32603)
        let msg := (errObj.getObjValAs? String "message").toOption.getD errObj.compress
        return .error s!"JSON-RPC error ({code}): {msg}"
      match rpcObj.getObjVal? "result" with
      | .ok res => return .ok res
      | .error _ => return .error s!"missing 'result' in JSON-RPC response from {mcpUrl}"

/-- Probe `http://127.0.0.1:<port>/_lakeport/mcp` via fast `GET` health check to discover an
    unregistered local `lakeport dev` server. -/
def probeLocalPort (port : Nat) (timeoutMs : UInt32 := 300) : IO (Option DevServerEntry) := do
  if port == 0 || port > 65535 then return none
  let respOpt ← try
      some <$> Ffi.httpRequest "127.0.0.1" (UInt32.ofNat port) "GET" "/_lakeport/mcp"
        "Accept: application/json" "" timeoutMs
    catch _ =>
      pure none
  let some resp := respOpt | return none
  if resp.status != 200 then return none
  match Lean.Json.parse resp.body with
  | .error _ => return none
  | .ok j =>
    if (j.getObjValAs? String "protocol").toOption != some "mcp-streamable-http" then
      return none
    let pidNat := (j.getObjValAs? Nat "pid").toOption.getD 0
    let projDir := (j.getObjValAs? String "projectDir").toOption.getD ""
    let projName := (j.getObjValAs? String "projectName").toOption.getD "unknown"
    let startedAt := (j.getObjValAs? String "startedAt").toOption.getD ""
    let logFile := (j.getObjValAs? String "logFile").toOption.getD ""
    return some {
      pid := UInt32.ofNat pidNat
      port := port
      host := "127.0.0.1"
      bindHost := "127.0.0.1"
      mcpEnabled := true
      mcpUrl := s!"http://127.0.0.1:{port}/_lakeport/mcp"
      devUrl := s!"http://127.0.0.1:{port}/"
      projectDir := projDir
      projectName := projName
      logFile := logFile
      startedAt := startedAt
      registryFile := none
    }

/-- Probe a specific MCP URL (`--url`) via `GET` health check or `initialize` fallback. -/
def probeMcpUrl (mcpUrl : String) (timeoutMs : UInt32 := 1500) : IO (Option DevServerEntry) := do
  let .ok parsed := parseHttpUrl mcpUrl | return none
  let respOpt ← try
      some <$> Ffi.httpRequest parsed.host parsed.port "GET" parsed.path
        "Accept: application/json" "" timeoutMs
    catch _ =>
      pure none
  if let some resp := respOpt then
    if resp.status == 200 then
      if let .ok j := Lean.Json.parse resp.body then
        let pidNat := (j.getObjValAs? Nat "pid").toOption.getD 0
        let projDir := (j.getObjValAs? String "projectDir").toOption.getD ""
        let projName := (j.getObjValAs? String "projectName").toOption.getD "external"
        let startedAt := (j.getObjValAs? String "startedAt").toOption.getD ""
        let logFile := (j.getObjValAs? String "logFile").toOption.getD ""
        return some {
          pid := UInt32.ofNat pidNat
          port := parsed.port.toNat
          host := parsed.host
          bindHost := parsed.host
          mcpEnabled := true
          mcpUrl := parsed.fullUrl
          devUrl := s!"http://{parsed.host}:{parsed.port}/"
          projectDir := projDir
          projectName := projName
          logFile := logFile
          startedAt := startedAt
          registryFile := none
        }
  return none

end LakeportCli.Mcp.Registry
