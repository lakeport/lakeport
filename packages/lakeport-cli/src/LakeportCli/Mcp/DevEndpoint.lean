import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Project
import LakeportCli.Mcp.Protocol
import LakeportCli.Mcp.Registry
import LakeportCli.Mcp.Inspect

/-!
# `LakeportCli.Mcp.DevEndpoint` — Tier-1 Built-in Dev Server MCP Endpoint (`/_lakeport/mcp`)

Implements Next.js 16's built-in `/_next/mcp` pattern for `lakeport dev`:
- Streamable HTTP JSON-RPC 2.0 endpoint at `POST /_lakeport/mcp` (`200 OK` JSON / `202 Accepted` for notifications),
  `GET /_lakeport/mcp` (JSON health/discovery descriptor or `299` SSE keep-alive stream), and `DELETE /_lakeport/mcp`.
- Browser client/HMR error ingestion endpoint at `POST /_lakeport/client-error` (`DELETE` to clear).
- Ring-buffered dev + build + HMR + client logs mirrored to `~/.cache/lakeport/dev-logs/dev-<pid>-<port>.log`.
- Live runtime, compiler, route, page, log, incremental check, and formal proof inventory tools:
  `get_project_metadata`, `get_errors`, `get_routes`, `get_page_metadata`,
  `get_logs`, `get_compilation_issues`, `get_proof_inventory`.
-/
namespace LakeportCli.Mcp.DevEndpoint

open LakeportCli.Mcp.Protocol

def maxLogRingEntries : Nat := 500
def maxClientErrors : Nat := 128

structure DevLogEntry where
  seq : Nat
  timestamp : String
  level : String    -- "info" | "warn" | "error"
  source : String   -- "server" | "build" | "hmr" | "client" | "mcp"
  message : String
  deriving Inhabited

namespace DevLogEntry

def toJson (e : DevLogEntry) : Lean.Json :=
  Lean.Json.mkObj [
    ("seq", .num e.seq),
    ("timestamp", .str e.timestamp),
    ("level", .str e.level),
    ("source", .str e.source),
    ("message", .str e.message)
  ]

end DevLogEntry

structure ClientErrorEntry where
  seq : Nat
  timestamp : String
  kind : String     -- "runtime" | "unhandledrejection" | "hmr" | "invariant" | "console"
  message : String
  url : Option String := none
  line : Option Nat := none
  col : Option Nat := none
  stack : Option String := none
  deriving Inhabited

namespace ClientErrorEntry

def toJson (e : ClientErrorEntry) : Lean.Json :=
  Lean.Json.mkObj [
    ("seq", .num e.seq),
    ("timestamp", .str e.timestamp),
    ("kind", .str e.kind),
    ("message", .str e.message),
    ("url", match e.url with | some u => .str u | none => .null),
    ("line", match e.line with | some l => .num l | none => .null),
    ("col", match e.col with | some c => .num c | none => .null),
    ("stack", match e.stack with | some s => .str s | none => .null)
  ]

end ClientErrorEntry

structure DevMcpState where
  mcpEnabled : Bool
  pid : UInt32
  bindHost : String
  connHost : String
  portRef : IO.Ref Nat
  projectDir : System.FilePath
  projectName : String
  startedAt : String
  logFileRef : IO.Ref System.FilePath
  registryFileRef : IO.Ref (Option System.FilePath)
  nextLogSeqRef : IO.Ref Nat
  logsRef : IO.Ref (Array DevLogEntry)
  nextClientErrSeqRef : IO.Ref Nat
  clientErrorsRef : IO.Ref (Array ClientErrorEntry)
  compilerDiagsRef : IO.Ref (Array Diag)
  buildStatusRef : IO.Ref String          -- "ok" | "error"
  failedPhaseRef : IO.Ref (Option String)
  lastBuildAtRef : IO.Ref String
  reloadCountRef : IO.Ref Nat
  cssSwapCountRef : IO.Ref Nat
  wasmSwapCountRef : IO.Ref Nat
  watchedCountRef : IO.Ref Nat
  activeClientsRef : IO.Ref Nat

/-- Initialize `DevMcpState` prior to binding the listening socket. -/
def initState (mcpEnabled : Bool) (projectDir : System.FilePath) (projectName : String)
    (bindHost : String) (requestedPort : UInt32) (initDiags : Array Diag)
    (watchedCount : Nat) : IO DevMcpState := do
  let absRoot ← Project.resolvePath projectDir
  let pid ← IO.Process.getPID
  let startedAt ← Ffi.utcIso8601
  let connHost := Registry.connectableHost bindHost
  let logsDir ← Registry.getDevLogsDir
  let initialLogFp := logsDir / s!"dev-{pid}-{requestedPort}.log"
  return {
    mcpEnabled
    pid
    bindHost := if bindHost.isEmpty then "0.0.0.0" else bindHost
    connHost
    portRef := ← IO.mkRef requestedPort.toNat
    projectDir := absRoot
    projectName
    startedAt
    logFileRef := ← IO.mkRef initialLogFp
    registryFileRef := ← IO.mkRef none
    nextLogSeqRef := ← IO.mkRef 1
    logsRef := ← IO.mkRef #[]
    nextClientErrSeqRef := ← IO.mkRef 1
    clientErrorsRef := ← IO.mkRef #[]
    compilerDiagsRef := ← IO.mkRef initDiags
    buildStatusRef := ← IO.mkRef "ok"
    failedPhaseRef := ← IO.mkRef none
    lastBuildAtRef := ← IO.mkRef startedAt
    reloadCountRef := ← IO.mkRef 1
    cssSwapCountRef := ← IO.mkRef 0
    wasmSwapCountRef := ← IO.mkRef 0
    watchedCountRef := ← IO.mkRef watchedCount
    activeClientsRef := ← IO.mkRef 0
  }

/-- Append a structured entry to the in-memory ring buffer AND the disk-backed dev log file. -/
def appendLog (st : DevMcpState) (level : String) (source : String) (message : String) : IO Unit := do
  let ts ← Ffi.utcIso8601
  let seq ← st.nextLogSeqRef.get
  st.nextLogSeqRef.set (seq + 1)
  let entry : DevLogEntry := { seq, timestamp := ts, level, source, message }
  let prev ← st.logsRef.get
  let pushed := prev.push entry
  let bounded :=
    if pushed.size > maxLogRingEntries then
      pushed.extract (pushed.size - maxLogRingEntries) pushed.size
    else
      pushed
  st.logsRef.set bounded
  let logFp ← st.logFileRef.get
  let lineText := s!"[{ts}] [{level.toUpper}] [{source}] {message}\n"
  try
    let h ← IO.FS.Handle.mk logFp .append
    h.putStr lineText
    h.flush
  catch _ =>
    pure ()

/-- Record an incremental build/HMR outcome into `DevMcpState`. -/
def recordBuildOutcome (st : DevMcpState) (ok : Bool) (diags : Array Diag)
    (failedPhase : Option String := none) : IO Unit := do
  let ts ← Ffi.utcIso8601
  st.compilerDiagsRef.set diags
  st.buildStatusRef.set (if ok then "ok" else "error")
  st.failedPhaseRef.set failedPhase
  st.lastBuildAtRef.set ts

/-- Called immediately when the TCP socket binds `actualPort` (before `readyPortFile` is written). -/
def onSocketBound (st : DevMcpState) (actualPort : Nat) : IO Unit := do
  st.portRef.set actualPort
  let logsDir ← Registry.getDevLogsDir
  let boundLogFp := logsDir / s!"dev-{st.pid}-{actualPort}.log"
  let prevLogFp ← st.logFileRef.get
  if prevLogFp.toString != boundLogFp.toString then
    if ← prevLogFp.pathExists then
      try IO.FS.rename prevLogFp boundLogFp catch _ => pure ()
    st.logFileRef.set boundLogFp
  let devUrl := s!"http://{st.connHost}:{actualPort}/"
  let mcpUrl := if st.mcpEnabled then s!"http://{st.connHost}:{actualPort}/_lakeport/mcp" else ""
  let regEntry : Registry.DevServerEntry := {
    pid := st.pid
    port := actualPort
    host := st.connHost
    bindHost := st.bindHost
    mcpEnabled := st.mcpEnabled
    mcpUrl
    devUrl
    projectDir := st.projectDir.toString
    projectName := st.projectName
    logFile := boundLogFp.toString
    startedAt := st.startedAt
  }
  let regFp ← Registry.writeRegistryEntry regEntry
  st.registryFileRef.set (some regFp)
  appendLog st "info" "server"
    s!"Bound http://{st.bindHost}:{actualPort}/ (MCP: {if st.mcpEnabled then mcpUrl else "disabled"})"

/-- Clean up the active dev-server registry entry on shutdown. -/
def cleanupState (st : DevMcpState) : IO Unit := do
  let regOpt ← st.registryFileRef.get
  Registry.removeRegistryFile regOpt
  st.registryFileRef.set none

private def buildDevServerSummaryJson (st : DevMcpState) : IO Lean.Json := do
  let port ← st.portRef.get
  let logFp ← st.logFileRef.get
  let status ← st.buildStatusRef.get
  let failedPhase ← st.failedPhaseRef.get
  let lastBuildAt ← st.lastBuildAtRef.get
  let reloads ← st.reloadCountRef.get
  let cssSwaps ← st.cssSwapCountRef.get
  let wasmSwaps ← st.wasmSwapCountRef.get
  let watched ← st.watchedCountRef.get
  let clients ← st.activeClientsRef.get
  pure <| Lean.Json.mkObj [
    ("pid", .num st.pid.toNat),
    ("port", .num port),
    ("host", .str st.connHost),
    ("bindHost", .str st.bindHost),
    ("devUrl", .str s!"http://{st.connHost}:{port}/"),
    ("mcpEnabled", .bool st.mcpEnabled),
    ("mcpUrl", if st.mcpEnabled then .str s!"http://{st.connHost}:{port}/_lakeport/mcp" else .null),
    ("startedAt", .str st.startedAt),
    ("lastBuildAt", .str lastBuildAt),
    ("buildStatus", .str status),
    ("failedPhase", match failedPhase with | some p => .str p | none => .null),
    ("reloadCount", .num reloads),
    ("cssSwapCount", .num cssSwaps),
    ("wasmSwapCount", .num wasmSwaps),
    ("watchedFileCount", .num watched),
    ("activeConnectedClients", .num clients),
    ("logFile", .str logFp.toString)
  ]

/-! ## Tier-1 MCP Tool Definitions -/

def tier1Tools : Array ToolDef := #[
  {
    name := "get_project_metadata"
    title := some "Get Lakeport Project Metadata"
    description := "Returns project root, lakefile.toml configuration, multi-platform targets, active dev server URL/port, .lp/.lean/.css module inventory, Wasm/Wire3/.lpcss artifact sizes & SHA-256 hashes, and Lean 4.35 toolchain info."
    inputSchema := mkObjectSchema []
  },
  {
    name := "get_errors"
    title := some "Get Live Compiler & Browser Runtime Errors"
    description := "Returns current structured compiler diagnostics (.lp TSX, .lpcss CSS-subset, and Lean 4 typechecker/proof errors mapped back to exact .lp line/column coordinates) plus any browser runtime/HMR errors posted to /_lakeport/client-error."
    inputSchema := mkObjectSchema [
      ("refresh", propBoolean "If true, triggers a fresh incremental compiler check before returning diagnostics (default: false)."),
      ("clearClientErrors", propBoolean "If true, clears buffered browser client errors after reading them (default: false).")
    ]
  },
  {
    name := "get_routes"
    title := some "Get Typed LakeportRouter & SSG Routes"
    description := "Returns discovered LakeportRouter route inductive definitions, UrlCodec segment/path templates, LawfulUrlCodec round-trip proof declarations, Presentation classifiers, ssgRoutes/staticOnlyRoutes config, and pre-rendered SSG manifest."
    inputSchema := mkObjectSchema []
  },
  {
    name := "get_page_metadata"
    title := some "Get Dev Build, LPCSS & StyledApp Session Metadata"
    description := "Returns current dev build/session metadata: rendered HTML/SSG snapshot summary, compiled .lpcss binary rule/keyframe/layer counts, global CSS class count, StyledApp descriptor/profile/epoch/capacity limits, and active connected dev clients."
    inputSchema := mkObjectSchema []
  },
  {
    name := "get_logs"
    title := some "Get Dev Server, Build & Client Logs"
    description := "Returns ring-buffered recent dev server, incremental build, HMR, and browser client logs along with the disk-backed log file path under ~/.cache/lakeport/dev-logs/."
    inputSchema := mkObjectSchema [
      ("limit", propInteger "Maximum number of recent log entries to return (default: 100, max: 500)."),
      ("source", propString "Optional filter by log source." #["server", "build", "hmr", "client", "mcp"]),
      ("level", propString "Optional filter by log severity." #["info", "warn", "error"])
    ]
  },
  {
    name := "get_compilation_issues"
    title := some "Run Incremental Lakeport Check & Get Diagnostics"
    description := "Triggers an incremental `lakeport check` pass on the active project (without requiring a full release bundle) and returns structured JSON diagnostics mapped back to .lp/.lean/.css source positions."
    inputSchema := mkObjectSchema [
      ("target", propString "Target platform to typecheck (default: 'web')." Project.allBuildTargets),
      ("precheck", propBoolean "Run fast .lp/.css structural precheck before Lean elaboration (default: true).")
    ] (additionalProps := false)
    idempotentHint := true
  },
  {
    name := "get_proof_inventory"
    title := some "Get Formal Proof & Trust Inventory"
    description := "Scans project Lean/.lp modules to report kernel-checked `theorem` declarations, `LawfulUrlCodec`/`MemoCell`/`Outbox`/`StyledApp` contract usage, distinct trust & totality occurrences (`sorry`, custom `axiom`, `unsafe`, `partial`, `!` panicking accessors, `@[extern]`, `native_decide`), `.olean` elaboration freshness, and Stage 3b pin verification status."
    inputSchema := mkObjectSchema [
      ("target", propString "Target module graph to inspect (default: 'web')." Project.allBuildTargets),
      ("includeSdk", propBoolean "Include full theorem list from Lakeport SDK packages in addition to per-package counts (default: false).")
    ]
  },
  {
    name := "get_reachability"
    title := some "Get Cross-Module Reachability, Dead Code & Contract-Retirement Impact"
    description := "Analyzes Lean 4 `.ilean` reference graphs and `.lp` source maps rooted at `LakeportAppRoot` to report unreachable declarations (`eslint`/`oxlint`-style dead code), runtime-unreachable declarations anchored solely by proofs (`proofAnchoredDeclarations` + `anchoringTheorems`), orphaned theorems, unreachable modules, and optional `whatIfImpact` cascades when retiring symbols/modules (`excludeSymbols` / `excludeModules`)."
    inputSchema := mkObjectSchema [
      ("target", propString "Target module graph to analyze (default: 'web')." Project.allBuildTargets),
      ("refresh", propBoolean "Trigger a fresh incremental `lakeport check` before analyzing `.ilean` graphs (default: false; auto-runs if `.ilean` files are missing)."),
      ("includeDeps", propBoolean "Include external sibling `[[require]]` packages outside `projectRoot` in reported declarations (default: false)."),
      ("excludeSymbols", propStringArray "Optional symbol names or namespace prefixes (e.g. ['Harbor.Contract.V1']) to simulate removing and compute cascading dead code & orphaned proofs."),
      ("excludeModules", propStringArray "Optional module names (e.g. ['HarborContract.V1', 'Domain.WireLp1']) to simulate removing and compute cascading dead code & orphaned proofs.")
    ]
  }
]

def tier1Resources : Array ResourceDef := #[
  {
    uri := "lakeport://project/metadata"
    name := "Project Metadata & Artifacts"
    description := "Live Lakeport project configuration, module inventory, and Wasm/LPCSS artifact sizes."
  },
  {
    uri := "lakeport://project/errors"
    name := "Live Compiler & Browser Errors"
    description := "Current .lp-mapped compiler/typechecker diagnostics and browser runtime errors."
  },
  {
    uri := "lakeport://project/routes"
    name := "Typed Router & SSG Routes"
    description := "Discovered LakeportRouter inductives, UrlCodec templates, and LawfulUrlCodec proofs."
  },
  {
    uri := "lakeport://project/proofs"
    name := "Formal Proof & Trust Inventory"
    description := "Proven theorems, domain contracts, sorry/unsafe/partial/! audit, and Stage 3b verification."
  },
  {
    uri := "lakeport://project/reachability"
    name := "Cross-Module Reachability & Dead-Code Report"
    description := "Elaborator-backed runtime reachability, unused `.lp`/`.lean` declarations, proof-anchored helpers, and orphaned theorems."
  },
  {
    uri := "lakeport://project/logs"
    name := "Dev Server & HMR Logs"
    description := "Ring-buffered dev server, build, HMR, and client logs."
  }
]

/-! ## Tool Execution Implementations -/

private def computeErrorsJson (st : DevMcpState) (refresh : Bool) (clearClient : Bool) : IO Lean.Json := do
  if refresh then
    if let .ok (_, diags, ok, failedPhase) ← Inspect.runCompilationIssues st.projectDir "web" true then
      recordBuildOutcome st ok diags failedPhase
  let diags ← st.compilerDiagsRef.get
  let mut diagJsons : Array Lean.Json := #[]
  for d in diags do
    diagJsons := diagJsons.push (← Inspect.enrichDiagJson st.projectDir d)
  let clientErrs ← st.clientErrorsRef.get
  if clearClient then
    st.clientErrorsRef.set #[]
  let buildStatus ← st.buildStatusRef.get
  let failedPhase ← st.failedPhaseRef.get
  let lastBuildAt ← st.lastBuildAtRef.get
  let compErrCnt := (diags.filter (·.severity == "error")).size
  let compWarnCnt := (diags.filter (·.severity != "error")).size
  let totalErrors := compErrCnt + clientErrs.size
  return Lean.Json.mkObj [
    ("projectRoot", .str st.projectDir.toString),
    ("projectName", .str st.projectName),
    ("healthy", .bool (totalErrors == 0 && buildStatus == "ok")),
    ("buildStatus", .str buildStatus),
    ("failedPhase", match failedPhase with | some p => .str p | none => .null),
    ("lastBuildAt", .str lastBuildAt),
    ("counts", Lean.Json.mkObj [
      ("totalErrors", .num totalErrors),
      ("compilerErrors", .num compErrCnt),
      ("compilerWarnings", .num compWarnCnt),
      ("clientErrors", .num clientErrs.size)
    ]),
    ("compilerDiagnostics", .arr diagJsons),
    ("clientErrors", .arr (clientErrs.map ClientErrorEntry.toJson))
  ]

private def computeLogsJson (st : DevMcpState) (limit : Nat) (sourceOpt : Option String)
    (levelOpt : Option String) : IO Lean.Json := do
  let allLogs ← st.logsRef.get
  let filtered := allLogs.filter fun e =>
    let srcOk := match sourceOpt with | some s => e.source == s | none => true
    let lvlOk := match levelOpt with | some l => e.level == l | none => true
    srcOk && lvlOk
  let capped := Nat.max 1 (Nat.min limit maxLogRingEntries)
  let tail :=
    if filtered.size > capped then
      filtered.extract (filtered.size - capped) filtered.size
    else
      filtered
  let logFp ← st.logFileRef.get
  return Lean.Json.mkObj [
    ("projectRoot", .str st.projectDir.toString),
    ("projectName", .str st.projectName),
    ("logFile", .str logFp.toString),
    ("ringBufferCapacity", .num maxLogRingEntries),
    ("bufferedCount", .num allLogs.size),
    ("returnedCount", .num tail.size),
    ("entries", .arr (tail.map DevLogEntry.toJson))
  ]

/-- Execute one Tier-1 tool by name and return a structured MCP `CallToolResult`. -/
def callTier1Tool (st : DevMcpState) (toolName : String) (args : Lean.Json) : IO Lean.Json := do
  match toolName with
  | "get_project_metadata" =>
    let devSummary ← buildDevServerSummaryJson st
    match ← Inspect.inspectProjectMetadata st.projectDir (some devSummary) with
    | .ok j => return mkToolResult j false
    | .error e => return mkToolResult (Lean.Json.mkObj [("error", .str e)]) true

  | "get_errors" =>
    let refresh := (getArgBool? args "refresh").getD false
    let clearClient := (getArgBool? args "clearClientErrors").getD false
    let j ← computeErrorsJson st refresh clearClient
    return mkToolResult j false

  | "get_routes" =>
    match ← Inspect.inspectRoutes st.projectDir with
    | .ok j => return mkToolResult j false
    | .error e => return mkToolResult (Lean.Json.mkObj [("error", .str e)]) true

  | "get_page_metadata" =>
    let devSummary ← buildDevServerSummaryJson st
    match ← Inspect.inspectPageMetadata st.projectDir devSummary with
    | .ok j => return mkToolResult j false
    | .error e => return mkToolResult (Lean.Json.mkObj [("error", .str e)]) true

  | "get_logs" =>
    let limit := (getArgNat? args "limit").getD 100
    let srcOpt := getArgStr? args "source"
    let lvlOpt := getArgStr? args "level"
    let j ← computeLogsJson st limit srcOpt lvlOpt
    return mkToolResult j false

  | "get_compilation_issues" =>
    let target := (getArgStr? args "target").getD "web"
    let precheck := (getArgBool? args "precheck").getD true
    match ← Inspect.runCompilationIssues st.projectDir target precheck with
    | .ok (payload, diags, ok, failedPhase) =>
      if target == "web" then
        recordBuildOutcome st ok diags failedPhase
      let errCnt := (diags.filter (·.severity == "error")).size
      appendLog st (if ok then "info" else "warn") "mcp"
        s!"get_compilation_issues ({target}): ok={ok}, errors={errCnt}"
      return mkToolResult payload false
    | .error e =>
      return mkToolResult (Lean.Json.mkObj [("error", .str e)]) true

  | "get_proof_inventory" =>
    let target := (getArgStr? args "target").getD "web"
    let includeSdk := (getArgBool? args "includeSdk").getD false
    match ← Inspect.inspectProofInventory st.projectDir target includeSdk with
    | .ok j => return mkToolResult j false
    | .error e => return mkToolResult (Lean.Json.mkObj [("error", .str e)]) true

  | "get_reachability" =>
    let target := (getArgStr? args "target").getD "web"
    let refresh := (getArgBool? args "refresh").getD false
    let includeDeps := (getArgBool? args "includeDeps").getD false
    let excludeSymbols := getArgStrArray args "excludeSymbols"
    let excludeModules := getArgStrArray args "excludeModules"
    let opts : Reachability.ReachabilityOptions := {
      target
      ensureCompiled := refresh
      includeDeps
      excludeSymbols
      excludeModules
    }
    match ← Inspect.inspectReachability st.projectDir opts with
    | .ok j => return mkToolResult j false
    | .error e => return mkToolResult (Lean.Json.mkObj [("error", .str e)]) true

  | unknown =>
    return mkToolResult
      (Lean.Json.mkObj [("error", .str s!"unknown tool '{unknown}' on /_lakeport/mcp")]) true

/-- Dispatch a single MCP JSON-RPC method against `DevMcpState`. -/
def handleMcpMethod (st : DevMcpState) (method : String) (paramsOpt : Option Lean.Json) :
    IO (Except RpcError Lean.Json) := do
  let params := paramsOpt.getD (Lean.Json.mkObj [])
  match method with
  | "initialize" =>
    let instructions :=
      s!"Connected to live Lakeport dev server for '{st.projectName}' ({st.projectDir}). " ++
      "Use `get_errors` and `get_compilation_issues` for .lp-mapped Lean 4 / CSS diagnostics, " ++
      "`get_reachability` for cross-module dead-code / proof-anchor / contract-retirement analysis, " ++
      "`get_proof_inventory` to inspect kernel-checked theorems and trust boundaries, " ++
      "`get_routes` for typed LakeportRouter & SSG routes, and `get_page_metadata` / `get_logs` for runtime state."
    return .ok (mkInitializeResult "lakeport-dev-mcp" instructions paramsOpt true)

  | "notifications/initialized" | "notifications/cancelled" =>
    return .ok (Lean.Json.mkObj [])

  | "ping" =>
    return .ok (Lean.Json.mkObj [])

  | "tools/list" =>
    return .ok <| Lean.Json.mkObj [
      ("tools", .arr (tier1Tools.map ToolDef.toJson))
    ]

  | "tools/call" =>
    let some toolName := getArgStr? params "name" | do
      return .error { code := errInvalidParams, message := "tools/call requires string parameter 'name'" }
    if !tier1Tools.any (·.name == toolName) then
      return .error { code := errInvalidParams, message := s!"Unknown tool: '{toolName}'" }
    let args := getArgObj params "arguments"
    let res ← callTier1Tool st toolName args
    return .ok res

  | "resources/list" =>
    return .ok <| Lean.Json.mkObj [
      ("resources", .arr (tier1Resources.map ResourceDef.toJson))
    ]

  | "resources/read" =>
    let some uri := getArgStr? params "uri" | do
      return .error { code := errInvalidParams, message := "resources/read requires string parameter 'uri'" }
    let payloadJson ← match uri with
      | "lakeport://project/metadata" =>
        let devSummary ← buildDevServerSummaryJson st
        match ← Inspect.inspectProjectMetadata st.projectDir (some devSummary) with
        | .ok j => pure j
        | .error e => return .error { code := errInternalError, message := e }
      | "lakeport://project/errors" =>
        computeErrorsJson st false false
      | "lakeport://project/routes" =>
        match ← Inspect.inspectRoutes st.projectDir with
        | .ok j => pure j
        | .error e => return .error { code := errInternalError, message := e }
      | "lakeport://project/proofs" =>
        match ← Inspect.inspectProofInventory st.projectDir "web" false with
        | .ok j => pure j
        | .error e => return .error { code := errInternalError, message := e }
      | "lakeport://project/reachability" =>
        match ← Inspect.inspectReachability st.projectDir { target := "web", ensureCompiled := false } with
        | .ok j => pure j
        | .error e => return .error { code := errInternalError, message := e }
      | "lakeport://project/logs" =>
        computeLogsJson st 100 none none
      | _ =>
        return .error { code := errInvalidParams, message := s!"Unknown resource URI: '{uri}'" }
    return .ok (mkResourceReadResult uri "application/json" (payloadJson.pretty 2))

  | other =>
    return .error { code := errMethodNotFound, message := s!"Method not found: '{other}'" }

/-! ## Raw HTTP Callback (`onHttp` for `/_lakeport/*`) -/

private def mkHttpWireReply (status : Nat) (contentType : String) (body : String) : String :=
  s!"{status}\n{contentType}\n{body}"

private def getHeaderIgnoreCase (rawHeaders : String) (wantName : String) : Option String :=
  let want := wantName.toLower
  (rawHeaders.splitOn "\r\n").findSome? fun line =>
    match line.splitOn ":" with
    | k :: vs =>
      if (strTrim k).toLower == want then some (strTrim (":".intercalate vs)) else none
    | [] => none

private def containsSubCi (s sub : String) : Bool :=
  !sub.isEmpty && (s.toLower.splitOn sub.toLower).length > 1

private def handleClientErrorEndpoint (st : DevMcpState) (method : String) (body : String) : IO String := do
  if method == "DELETE" then
    st.clientErrorsRef.set #[]
    return mkHttpWireReply 200 "application/json; charset=utf-8" "{\"ok\":true,\"cleared\":true}\n"
  if method != "POST" then
    return mkHttpWireReply 405 "application/json; charset=utf-8" "{\"error\":\"Method Not Allowed\"}\n"

  let ts ← Ffi.utcIso8601
  let seq ← st.nextClientErrSeqRef.get
  st.nextClientErrSeqRef.set (seq + 1)

  let entry : ClientErrorEntry :=
    match Lean.Json.parse body with
    | .ok j =>
      let kind := (getArgStr? j "kind").getD "runtime"
      let msg := (getArgStr? j "message").getD (strTake (strTrim body) 500)
      let url := getArgStr? j "url"
      let line := getArgNat? j "line"
      let col := getArgNat? j "col"
      let stack := getArgStr? j "stack"
      { seq, timestamp := ts, kind, message := msg, url, line, col, stack }
    | .error _ =>
      { seq, timestamp := ts, kind := "runtime", message := strTake (strTrim body) 500 }

  let prev ← st.clientErrorsRef.get
  let pushed := prev.push entry
  let bounded :=
    if pushed.size > maxClientErrors then
      pushed.extract (pushed.size - maxClientErrors) pushed.size
    else
      pushed
  st.clientErrorsRef.set bounded
  appendLog st "error" "client" s!"[{entry.kind}] {entry.message}"

  let resp := Lean.Json.mkObj [
    ("ok", .bool true),
    ("recorded", .bool true),
    ("seq", .num seq),
    ("totalClientErrors", .num bounded.size)
  ]
  return mkHttpWireReply 200 "application/json; charset=utf-8" (resp.compress ++ "\n")

/-- Primary HTTP handler passed to `Ffi.devServeExt` for `/_lakeport/*` routes. -/
def handleHttpRequest (st : DevMcpState) (reqJsonRaw : String) : IO String := do
  let reqJson ← match Lean.Json.parse reqJsonRaw with
    | .ok j => pure j
    | .error _ =>
      return mkHttpWireReply 400 "application/json; charset=utf-8" "{\"error\":\"Malformed HTTP envelope\"}\n"

  let method := ((reqJson.getObjValAs? String "method").toOption.getD "GET").toUpper
  let path := (reqJson.getObjValAs? String "path").toOption.getD ""
  let headers := (reqJson.getObjValAs? String "headers").toOption.getD ""
  let body := (reqJson.getObjValAs? String "body").toOption.getD ""
  if let .ok nSse := reqJson.getObjValAs? Nat "sseClients" then
    st.activeClientsRef.set nSse

  -- Browser runtime/HMR client error beacon (`/_lakeport/client-error`)
  if path == "/_lakeport/client-error" then
    if !st.mcpEnabled then
      return mkHttpWireReply 404 "application/json; charset=utf-8"
        "{\"error\":\"Lakeport dev MCP & client-error channel disabled\"}\n"
    return ← handleClientErrorEndpoint st method body

  -- Tier-1 MCP Streamable HTTP endpoint (`/_lakeport/mcp`)
  if path == "/_lakeport/mcp" || path == "/_lakeport/mcp/" then
    if !st.mcpEnabled then
      return mkHttpWireReply 404 "application/json; charset=utf-8"
        "{\"error\":\"Lakeport MCP endpoint disabled (--no-mcp or LAKEPORT_DISABLE_MCP=1)\"}\n"

    if method == "GET" || method == "HEAD" then
      let accept := (getHeaderIgnoreCase headers "Accept").getD ""
      let wantsPureSse := containsSubCi accept "text/event-stream" && !containsSubCi accept "application/json"
      if wantsPureSse && method == "GET" then
        -- Sentinel status `299` upgrades the socket to a dedicated SSE keep-alive stream in `cli_ffi.c`
        return mkHttpWireReply 299 "text/event-stream; charset=utf-8" ": lakeport-mcp-stream-ready\n\n"
      let port ← st.portRef.get
      let logFp ← st.logFileRef.get
      let clients ← st.activeClientsRef.get
      let health := Lean.Json.mkObj [
        ("ok", .bool true),
        ("protocol", .str "mcp-streamable-http"),
        ("protocolVersions", .arr (supportedProtocolVersions.map .str)),
        ("serverName", .str "lakeport-dev-mcp"),
        ("serverVersion", .str serverVersion),
        ("pid", .num st.pid.toNat),
        ("port", .num port),
        ("host", .str st.connHost),
        ("mcpUrl", .str s!"http://{st.connHost}:{port}/_lakeport/mcp"),
        ("projectDir", .str st.projectDir.toString),
        ("projectName", .str st.projectName),
        ("startedAt", .str st.startedAt),
        ("logFile", .str logFp.toString),
        ("activeClients", .num clients),
        ("tools", .arr (tier1Tools.map (fun t => .str t.name)))
      ]
      return mkHttpWireReply 200 "application/json; charset=utf-8" (health.compress ++ "\n")

    if method == "DELETE" then
      return mkHttpWireReply 200 "application/json; charset=utf-8" "{\"ok\":true}\n"

    if method == "POST" then
      match ← dispatchPayload body (handleMcpMethod st) with
      | none =>
        -- Per MCP Streamable HTTP spec (2025-03-26), notifications/responses with no output return `202 Accepted`
        return mkHttpWireReply 202 "text/plain; charset=utf-8" ""
      | some respJson =>
        return mkHttpWireReply 200 "application/json; charset=utf-8" (respJson.compress ++ "\n")

    return mkHttpWireReply 405 "application/json; charset=utf-8"
      "{\"error\":\"Method Not Allowed (expected GET, POST, or DELETE)\"}\n"

  return mkHttpWireReply 404 "application/json; charset=utf-8"
    s!"\{\"error\":\"Unknown /_lakeport endpoint: {path}\"}\n"

end LakeportCli.Mcp.DevEndpoint
