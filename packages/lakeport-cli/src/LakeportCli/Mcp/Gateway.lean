import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Project
import LakeportCli.Mcp.Protocol
import LakeportCli.Mcp.Registry
import LakeportCli.Mcp.Inspect
import LakeportCli.Mcp.Docs
import LakeportCli.Mcp.DevEndpoint
import LakeportCli.CheckDaemon

/-!
# `LakeportCli.Mcp.Gateway` — Tier-2 Thin Stdio MCP Connector & Offline Gateway (`lakeport mcp`)

Modeled after `next-devtools-mcp` in Next.js 16.2+:
- Speaks newline-delimited MCP JSON-RPC 2.0 over `stdin`/`stdout` (strictly keeping `stdout` pure JSON-RPC
  and routing any diagnostics to `stderr`).
- Works seamlessly **both** when one or more `lakeport dev` servers are running AND completely **offline**:
  - `lakeport_index`: Zero-config discovery of active `lakeport dev` servers + live tool/metadata query.
  - `lakeport_call`: Proxies any Tier-1 tool call (`get_errors`, `get_routes`, `get_project_metadata`,
    `get_page_metadata`, `get_logs`, `get_compilation_issues`, `get_proof_inventory`) to a live dev server.
  - `lakeport_docs`: Offline documentation & SDK contract search/reader over local `.md` and SDK `.lean` files.
  - `lakeport_check`: Runs incremental `.lp`-mapped compiler diagnostics + `get_proof_inventory` (delegating
    to a live `lakeport dev` server when running for that project, or executing directly offline).
-/
namespace LakeportCli.Mcp.Gateway

open LakeportCli.Mcp.Protocol

structure GatewayConfig where
  defaultProjectDir : Option System.FilePath := none
  defaultMcpUrl : Option String := none
  deriving Inhabited

def tier1ToolNames : Array String :=
  DevEndpoint.tier1Tools.map (·.name)

def gatewayTools : Array ToolDef := #[
  {
    name := "lakeport_index"
    title := some "Discover Running Lakeport Dev Servers"
    description := "Discovers all running local `lakeport dev` servers via the `~/.cache/lakeport/dev-servers/` registry (pruning stale PIDs) plus optional port/URL probes, queries each live server's `/_lakeport/mcp` `tools/list` and `get_project_metadata`, and returns the active server inventory."
    inputSchema := mkObjectSchema [
      ("probePorts", propIntArray "Optional extra localhost TCP ports (e.g. [8787, 3000]) to probe in addition to registry files."),
      ("includeMetadata", propBoolean "Query `get_project_metadata` and `tools/list` from each live server (default: true).")
    ]
  },
  {
    name := "lakeport_call"
    title := some "Call Live Lakeport Dev Server Tool"
    description := "Calls a Tier-1 runtime/compiler MCP tool (`get_project_metadata`, `get_errors`, `get_routes`, `get_page_metadata`, `get_logs`, `get_compilation_issues`, `get_proof_inventory`, `get_reachability`) on a running `lakeport dev` server. Auto-selects when unambiguous, or targets a specific server via `port`, `projectDir`, or `mcpUrl`."
    inputSchema := mkObjectSchema [
      ("toolName", propString "Tier-1 tool name to invoke on `/_lakeport/mcp`." tier1ToolNames),
      ("arguments", propAnyObject "Optional JSON object of arguments forwarded to the Tier-1 tool."),
      ("port", propInteger "Optional port of the target `lakeport dev` instance."),
      ("projectDir", propString "Optional project directory to match when multiple dev servers are running."),
      ("mcpUrl", propString "Optional explicit Streamable HTTP MCP URL (e.g. 'http://127.0.0.1:8787/_lakeport/mcp').")
    ] (required := #["toolName"])
  },
  {
    name := "lakeport_docs"
    title := some "Search & Read Local Lakeport Documentation (Offline)"
    description := "Works completely offline without a running dev server. Searches or reads Lakeport's authoritative local documentation (`README.md`, `AGENTS.md`, `docs/*.md`, `docs/mcp.md`, `docs/research/*.md`, `docs/implementation/*.md`, package READMEs, and `.lp`/`.lpcss`/`lakeport-router`/`lakeport-effects` SDK contracts), returning exact file paths, section headings, line numbers, and excerpts."
    inputSchema := mkObjectSchema [
      ("query", propString "Search keywords (e.g. 'LawfulUrlCodec router', 'lp tsx key', 'lpcss cascade', 'Outbox effects'). Omit to list catalog."),
      ("path", propString "Optional repo-relative or absolute file path (e.g. 'docs/mcp.md') to read directly."),
      ("category", propString "Optional category filter." #["overview", "architecture", "mcp", "sdk", "cli", "research", "implementation"]),
      ("limit", propInteger "Maximum number of search results or catalog entries to return (default: 12, max: 50)."),
      ("maxChars", propInteger "Maximum characters when reading a document by `path` (default: 12000).")
    ]
  },
  {
    name := "lakeport_check"
    title := some "Check Lakeport Project, Reachability & Formal Proofs (Offline or Live)"
    description := "Works offline (or delegates to a running `lakeport dev` server if active for the target project) to run incremental `.lp` TSX, `.lpcss` CSS-subset, and Lean 4 typechecker diagnostics mapped back to `.lp` line/column positions, combined with `.ilean` cross-module reachability / dead-code analysis (`reachability`, including unused `.lp`/`.lean` declarations, proof-anchored helpers, orphaned theorems, and optional `excludeSymbols`/`excludeModules` what-if cascades) and `get_proof_inventory`."
    inputSchema := mkObjectSchema [
      ("projectDir", propString "Path to the Lakeport project directory containing `lakefile.toml` (defaults to `--project` or current directory if it is a Lakeport project)."),
      ("target", propString "Platform target to check (default: 'web')." Project.allBuildTargets),
      ("precheck", propBoolean "Run fast `.lp`/`.css` structural precheck before Lean elaboration (default: true)."),
      ("includeReachability", propBoolean "Include `.ilean` cross-module reachability, dead-code, and orphaned-proof analysis alongside compiler diagnostics (default: true)."),
      ("includeDeps", propBoolean "Include external sibling `[[require]]` packages outside `projectRoot` in reachability declarations (default: false)."),
      ("excludeSymbols", propStringArray "Optional symbol names or prefixes (e.g. ['Harbor.Contract.V1']) to simulate removing and report cascading dead code & orphaned proofs."),
      ("excludeModules", propStringArray "Optional module names (e.g. ['HarborContract.V1', 'Domain.WireLp1']) to simulate removing and report cascading dead code & orphaned proofs."),
      ("includeProofInventory", propBoolean "Include `get_proof_inventory` results alongside compiler diagnostics (default: true)."),
      ("includeSdkTheorems", propBoolean "Include full SDK theorem declarations in proof inventory (default: false)."),
      ("preferOffline", propBoolean "Force offline in-process check even if a `lakeport dev` server is running for this project (default: false).")
    ]
  }
]

def gatewayResources : Array ResourceDef := #[
  {
    uri := "lakeport://docs/catalog"
    name := "Lakeport Documentation Catalog"
    description := "Offline index of Lakeport architecture, MCP, CLI, and SDK documentation."
  },
  {
    uri := "lakeport://docs/mcp"
    name := "Lakeport MCP Architecture & Tool Reference"
    description := "Two-tier MCP architecture (`/_lakeport/mcp` + `lakeport mcp`), configuration, and JSON-RPC flows."
    mimeType := "text/markdown"
  },
  {
    uri := "lakeport://docs/architecture"
    name := "Lakeport Architecture Specification"
    description := "Core Lean 4 / Wasm / Lakeport ABI5 / Wire Schema 3 architecture and verification gates."
    mimeType := "text/markdown"
  },
  {
    uri := "lakeport://dev-servers/active"
    name := "Active Lakeport Dev Servers"
    description := "Zero-config registry snapshot of currently running local `lakeport dev` servers."
  }
]

/-! ## Helper: Extract integer array argument -/

private def getArgNatArray (args : Lean.Json) (key : String) : Array Nat :=
  match args.getObjVal? key with
  | .ok (.arr xs) =>
    xs.filterMap fun x => (x.getNat?).toOption
  | _ => #[]

/-! ## 1. `lakeport_index` Implementation -/

private def unwrapStructuredToolResult (callRes : Lean.Json) : Lean.Json :=
  match callRes.getObjVal? "structuredContent" with
  | .ok sc => sc
  | .error _ => callRes

def execLakeportIndex (cfg : GatewayConfig) (args : Lean.Json) : IO Lean.Json := do
  let includeMeta := (getArgBool? args "includeMetadata").getD true
  let extraPorts := getArgNatArray args "probePorts"

  let mut entries ← Registry.scanActiveServers true

  -- Merge explicit `--url` server if configured and not already in registry
  if let some defUrl := cfg.defaultMcpUrl then
    if !entries.any (fun e => e.mcpUrl == defUrl) then
      if let some probed ← Registry.probeMcpUrl defUrl then
        if !entries.any (fun e => e.port == probed.port && e.host == probed.host) then
          entries := entries.push probed

  -- Merge optional `probePorts`
  for p in extraPorts do
    if !entries.any (fun e => e.port == p) then
      if let some probed ← Registry.probeLocalPort p then
        entries := entries.push probed

  let mut serverRows : Array Lean.Json := #[]
  let mut reachableCount : Nat := 0

  for entry in entries do
    if !entry.mcpEnabled || entry.mcpUrl.isEmpty then
      serverRows := serverRows.push <| Lean.Json.mkObj [
        ("pid", .num entry.pid.toNat),
        ("port", .num entry.port),
        ("host", .str entry.host),
        ("devUrl", .str entry.devUrl),
        ("mcpEnabled", .bool false),
        ("mcpUrl", .null),
        ("reachable", .bool false),
        ("projectDir", .str entry.projectDir),
        ("projectName", .str entry.projectName),
        ("startedAt", .str entry.startedAt)
      ]
      continue

    if !includeMeta then
      reachableCount := reachableCount + 1
      serverRows := serverRows.push (entry.toJson)
      continue

    let toolsRes ← Registry.callHttpJsonRpc entry.mcpUrl "tools/list" none 5000
    let metaRes ← Registry.callHttpJsonRpc entry.mcpUrl "tools/call"
      (some (Lean.Json.mkObj [("name", .str "get_project_metadata"), ("arguments", Lean.Json.mkObj [])])) 8000

    match toolsRes with
    | .error errMsg =>
      serverRows := serverRows.push <| Lean.Json.mkObj [
        ("pid", .num entry.pid.toNat),
        ("port", .num entry.port),
        ("host", .str entry.host),
        ("devUrl", .str entry.devUrl),
        ("mcpEnabled", .bool true),
        ("mcpUrl", .str entry.mcpUrl),
        ("reachable", .bool false),
        ("error", .str errMsg),
        ("projectDir", .str entry.projectDir),
        ("projectName", .str entry.projectName),
        ("startedAt", .str entry.startedAt)
      ]
    | .ok toolsPayload =>
      reachableCount := reachableCount + 1
      let toolNames : Array Lean.Json :=
        match toolsPayload.getObjVal? "tools" with
        | .ok (.arr ts) =>
          ts.filterMap fun t => (t.getObjValAs? String "name").toOption.map .str
        | _ => #[]
      let projMeta : Lean.Json :=
        match metaRes with
        | .ok mr => unwrapStructuredToolResult mr
        | .error e => Lean.Json.mkObj [("error", .str e)]
      serverRows := serverRows.push <| Lean.Json.mkObj [
        ("pid", .num entry.pid.toNat),
        ("port", .num entry.port),
        ("host", .str entry.host),
        ("devUrl", .str entry.devUrl),
        ("mcpEnabled", .bool true),
        ("mcpUrl", .str entry.mcpUrl),
        ("reachable", .bool true),
        ("projectDir", .str entry.projectDir),
        ("projectName", .str entry.projectName),
        ("logFile", if entry.logFile.isEmpty then .null else .str entry.logFile),
        ("startedAt", .str entry.startedAt),
        ("availableTools", .arr toolNames),
        ("projectMetadata", projMeta)
      ]

  let regDir ← Registry.getRegistryDir
  let payload := Lean.Json.mkObj [
    ("registryDir", .str regDir.toString),
    ("activeServerCount", .num entries.size),
    ("reachableMcpServerCount", .num reachableCount),
    ("servers", .arr serverRows),
    ("offlineCapabilities", .arr #[.str "lakeport_docs", .str "lakeport_check"]),
    ("hint", .str (
      if reachableCount > 0 then
        "Use `lakeport_call` with `toolName` to query live runtime/compiler state on an active dev server."
      else
        "No active `lakeport dev` MCP server detected. You can still use `lakeport_docs` and `lakeport_check` completely offline, or start `lakeport dev <project-dir>` for live HMR & browser telemetry."
    ))
  ]
  return mkToolResult payload false

/-! ## 2. `lakeport_call` Implementation -/

private def resolveTargetServerUrl (cfg : GatewayConfig) (args : Lean.Json) :
    IO (Except Lean.Json (String × Option Registry.DevServerEntry)) := do
  -- 1. Explicit `mcpUrl` in tool arguments
  if let some explicitUrl := getArgStr? args "mcpUrl" then
    return .ok (explicitUrl, none)

  let active ← Registry.scanActiveServers true
  let mcpActive := active.filter fun e => e.mcpEnabled && !e.mcpUrl.isEmpty

  -- 2. Explicit `port` in tool arguments
  if let some wantPort := getArgNat? args "port" then
    if let some hit := mcpActive.find? (fun e => e.port == wantPort) then
      return .ok (hit.mcpUrl, some hit)
    return .ok (s!"http://127.0.0.1:{wantPort}/_lakeport/mcp", none)

  -- 3. Explicit `projectDir` in tool arguments
  if let some projArg := getArgStr? args "projectDir" then
    let resolved ← Project.resolvePath (System.FilePath.mk projArg)
    let matchesProj := mcpActive.filter fun e => e.projectDir == resolved.toString
    if matchesProj.size == 1 then
      return .ok (matchesProj[0]!.mcpUrl, some matchesProj[0]!)
    if matchesProj.size > 1 then
      let latest := matchesProj.back!
      return .ok (latest.mcpUrl, some latest)
    return .error <| Lean.Json.mkObj [
      ("error", .str s!"No running `lakeport dev` MCP server found for project '{resolved}'"),
      ("activeServers", .arr (mcpActive.map Registry.DevServerEntry.toJson)),
      ("suggestion", .str "Use `lakeport_check` to typecheck and audit proofs offline, or start `lakeport dev` for that project.")
    ]

  -- 4. Explicit `--url` configured on `lakeport mcp` CLI
  if let some defUrl := cfg.defaultMcpUrl then
    return .ok (defUrl, none)

  -- 5. Default `--project` configured on `lakeport mcp` CLI
  if let some defProj := cfg.defaultProjectDir then
    let resolved ← Project.resolvePath defProj
    let matchesProj := mcpActive.filter fun e => e.projectDir == resolved.toString
    if !matchesProj.isEmpty then
      let chosen := matchesProj.back!
      return .ok (chosen.mcpUrl, some chosen)

  -- 6. Zero-config auto-selection when exactly 1 MCP-enabled `lakeport dev` server is running
  if mcpActive.size == 1 then
    return .ok (mcpActive[0]!.mcpUrl, some mcpActive[0]!)

  if mcpActive.isEmpty then
    return .error <| Lean.Json.mkObj [
      ("error", .str "No active `lakeport dev` server is currently running."),
      ("suggestion", .str "Start `lakeport dev <project-dir>` to use live Tier-1 tools via `lakeport_call`, or use `lakeport_check` and `lakeport_docs` which work offline.")
    ]

  return .error <| Lean.Json.mkObj [
    ("error", .str s!"Multiple ({mcpActive.size}) `lakeport dev` servers are running; specify `port`, `projectDir`, or `mcpUrl`."),
    ("activeServers", .arr (mcpActive.map Registry.DevServerEntry.toJson))
  ]

def execLakeportCall (cfg : GatewayConfig) (args : Lean.Json) : IO Lean.Json := do
  let some toolName := getArgStr? args "toolName" | do
    return mkToolResult (Lean.Json.mkObj [("error", .str "Missing required string parameter 'toolName'")]) true
  if !tier1ToolNames.contains toolName then
    return mkToolResult (Lean.Json.mkObj [
      ("error", .str s!"Unknown Tier-1 tool '{toolName}'"),
      ("validTools", .arr (tier1ToolNames.map .str))
    ]) true

  let toolArgs := getArgObj args "arguments"
  match ← resolveTargetServerUrl cfg args with
  | .error errJson =>
    return mkToolResult errJson true
  | .ok (targetUrl, entryOpt) =>
    let rpcParams := Lean.Json.mkObj [
      ("name", .str toolName),
      ("arguments", toolArgs)
    ]
    -- Compilation checks can take up to 180s on cold cache; quick queries take <5s
    let timeoutMs : UInt32 :=
      if toolName == "get_compilation_issues" || toolName == "get_errors" || toolName == "get_reachability" then 180000
      else 15000
    match ← Registry.callHttpJsonRpc targetUrl "tools/call" (some rpcParams) timeoutMs with
    | .error httpErr =>
      return mkToolResult (Lean.Json.mkObj [
        ("error", .str httpErr),
        ("targetMcpUrl", .str targetUrl),
        ("toolName", .str toolName)
      ]) true
    | .ok remoteCallRes =>
      let isErr := (remoteCallRes.getObjValAs? Bool "isError").toOption.getD false
      let inner := unwrapStructuredToolResult remoteCallRes
      let wrapped := Lean.Json.mkObj ([
        ("toolName", .str toolName),
        ("mcpUrl", .str targetUrl)
      ] ++
      (match entryOpt with
        | some e => [("projectName", .str e.projectName), ("projectDir", .str e.projectDir), ("port", .num e.port)]
        | none => []) ++
      [("result", inner)])
      return mkToolResult wrapped isErr

/-! ## 3. `lakeport_docs` Implementation -/

def execLakeportDocs (args : Lean.Json) : IO Lean.Json := do
  let queryOpt := getArgStr? args "query"
  let pathOpt := getArgStr? args "path"
  let catOpt := getArgStr? args "category"
  let limit := (getArgNat? args "limit").getD 12
  let maxChars := (getArgNat? args "maxChars").getD 12000
  match ← Docs.queryDocs queryOpt pathOpt catOpt limit maxChars with
  | .ok j => return mkToolResult j false
  | .error e => return mkToolResult (Lean.Json.mkObj [("error", .str e)]) true

/-! ## 4. `lakeport_check` Implementation -/

private def resolveCheckProjectDir (cfg : GatewayConfig) (args : Lean.Json) :
    IO (Except String System.FilePath) := do
  if let some p := getArgStr? args "projectDir" then
    return .ok (← Project.resolvePath (System.FilePath.mk p))
  if let some defProj := cfg.defaultProjectDir then
    return .ok (← Project.resolvePath defProj)
  let cwd ← IO.currentDir
  if ← (cwd / "lakefile.toml").pathExists then
    return .ok (← Project.resolvePath cwd)
  let active ← Registry.scanActiveServers true
  if active.size == 1 then
    return .ok (System.FilePath.mk active[0]!.projectDir)
  return .error
    "No `lakefile.toml` found in current directory; pass `projectDir` (e.g. 'examples/kanban') to `lakeport_check`."

def execLakeportCheck (cfg : GatewayConfig) (args : Lean.Json) : IO Lean.Json := do
  let projRoot ← match ← resolveCheckProjectDir cfg args with
    | .ok p => pure p
    | .error e => return mkToolResult (Lean.Json.mkObj [("error", .str e)]) true

  let target := (getArgStr? args "target").getD "web"
  let precheck := (getArgBool? args "precheck").getD true
  let includeReach := (getArgBool? args "includeReachability").getD true
  let includeDeps := (getArgBool? args "includeDeps").getD false
  let excludeSymbols := getArgStrArray args "excludeSymbols"
  let excludeModules := getArgStrArray args "excludeModules"
  let includeProofs := (getArgBool? args "includeProofInventory").getD true
  let includeSdk := (getArgBool? args "includeSdkTheorems").getD false
  let preferOffline := (getArgBool? args "preferOffline").getD false

  let reachOpts : Reachability.ReachabilityOptions := {
    target
    ensureCompiled := false
    includeDeps
    excludeSymbols
    excludeModules
  }

  -- Delegate to live `lakeport dev` server if one is running for `projRoot` (unless `preferOffline` is true)
  if !preferOffline then
    let active ← Registry.scanActiveServers true
    let liveMatch := active.find? fun e =>
      e.mcpEnabled && !e.mcpUrl.isEmpty && e.projectDir == projRoot.toString
    if let some srv := liveMatch then
      let compCall ← Registry.callHttpJsonRpc srv.mcpUrl "tools/call"
        (some (Lean.Json.mkObj [
          ("name", .str "get_compilation_issues"),
          ("arguments", Lean.Json.mkObj [("target", .str target), ("precheck", .bool precheck)])
        ])) 180000
      if let .ok compRes := compCall then
        let compPayload := unwrapStructuredToolResult compRes
        let checkOk := (compPayload.getObjValAs? Bool "ok").toOption.getD false
        let reachJson : Lean.Json ←
          if includeReach && checkOk then
            let rCall ← Registry.callHttpJsonRpc srv.mcpUrl "tools/call"
              (some (Lean.Json.mkObj [
                ("name", .str "get_reachability"),
                ("arguments", Lean.Json.mkObj [
                  ("target", .str target),
                  ("refresh", .bool false),
                  ("includeDeps", .bool includeDeps),
                  ("excludeSymbols", .arr (excludeSymbols.map .str)),
                  ("excludeModules", .arr (excludeModules.map .str))
                ])
              ])) 15000
            match rCall with
            | .ok rRes => pure (unwrapStructuredToolResult rRes)
            | .error e => pure (Lean.Json.mkObj [("error", .str e)])
          else
            pure .null
        let proofJson : Lean.Json ←
          if includeProofs then
            let prCall ← Registry.callHttpJsonRpc srv.mcpUrl "tools/call"
              (some (Lean.Json.mkObj [
                ("name", .str "get_proof_inventory"),
                ("arguments", Lean.Json.mkObj [("target", .str target), ("includeSdk", .bool includeSdk)])
              ])) 15000
            match prCall with
            | .ok prRes => pure (unwrapStructuredToolResult prRes)
            | .error e => pure (Lean.Json.mkObj [("error", .str e)])
          else
            pure .null
        let errsCall ← Registry.callHttpJsonRpc srv.mcpUrl "tools/call"
          (some (Lean.Json.mkObj [("name", .str "get_errors"), ("arguments", Lean.Json.mkObj [])])) 5000
        let clientErrs : Lean.Json :=
          match errsCall with
          | .ok er => ((unwrapStructuredToolResult er).getObjVal? "clientErrors").toOption.getD (.arr #[])
          | .error _ => .arr #[]
        let combined := Lean.Json.mkObj [
          ("ok", .bool checkOk),
          ("executionMode", .str "delegated-live-dev-server"),
          ("delegatedMcpUrl", .str srv.mcpUrl),
          ("projectRoot", .str projRoot.toString),
          ("target", .str target),
          ("compilation", compPayload),
          ("reachability", reachJson),
          ("clientErrors", clientErrs),
          ("proofInventory", proofJson)
        ]
        return mkToolResult combined false
      if let .error e := compCall then
        return mkToolResult (Lean.Json.mkObj [
          ("ok", .bool false),
          ("executionMode", .str "delegated-live-dev-server"),
          ("delegatedMcpUrl", .str srv.mcpUrl),
          ("projectRoot", .str projRoot.toString),
          ("target", .str target),
          ("error", .str e)
        ]) true

  -- Also delegate to a running `lakeport check --watch` / `--daemon` if present (unless `preferOffline`)
  if !preferOffline then
    let daemonReq : CheckDaemon.CheckRequest := {
      projectDir := projRoot
      target
      precheck
      runReachability := includeReach
      includeDeps
      excludeSymbols
      excludeModules
      emitC := false
      fastIncremental := false
    }
    if let some dResp ← CheckDaemon.tryQueryCheckDaemon daemonReq then
      let errCnt := (dResp.diags.filter (·.severity == "error")).size
      let warnCnt := (dResp.diags.filter (·.severity != "error")).size
      let compPayload := Lean.Json.mkObj [
        ("ok", .bool dResp.ok),
        ("projectRoot", .str projRoot.toString),
        ("target", .str target),
        ("precheck", .bool precheck),
        ("elapsedMs", .num dResp.elapsedMs),
        ("moduleCount", .num dResp.moduleCount),
        ("errorCount", .num errCnt),
        ("warningCount", .num warnCnt),
        ("failedPhase", match dResp.failedPhase with | some p => .str p | none => .null),
        ("usedLeanServer", .bool dResp.usedLeanServer),
        ("skippedGates", .arr (dResp.skippedGates.map .str)),
        ("diagnostics", .arr (dResp.diags.map Diag.toJson))
      ]
      let proofJson : Lean.Json ←
        if includeProofs then
          match ← Inspect.inspectProofInventory projRoot target includeSdk with
          | .ok pj => pure pj
          | .error pe => pure (Lean.Json.mkObj [("error", .str pe)])
        else
          pure .null
      let combined := Lean.Json.mkObj [
        ("ok", .bool dResp.ok),
        ("executionMode", .str "delegated-check-daemon"),
        ("projectRoot", .str projRoot.toString),
        ("target", .str target),
        ("compilation", compPayload),
        ("reachability", dResp.reachabilityJson.getD .null),
        ("proofInventory", proofJson)
      ]
      return mkToolResult combined false

  -- Offline direct execution in-process (`Build.checkProject ... (quiet := true)` keeps `stdout` pure!)
  let compOut ← Inspect.runCompilationIssues projRoot target precheck
  match compOut with
  | .error e =>
    return mkToolResult (Lean.Json.mkObj [
      ("ok", .bool false),
      ("executionMode", .str "offline-direct"),
      ("projectRoot", .str projRoot.toString),
      ("error", .str e)
    ]) true
  | .ok (compPayload, _, checkOk, _) =>
    let reachJson : Lean.Json ←
      if includeReach && checkOk then
        match ← Inspect.inspectReachability projRoot reachOpts with
        | .ok rj => pure rj
        | .error re => pure (Lean.Json.mkObj [("error", .str re)])
      else
        pure .null
    let proofJson : Lean.Json ←
      if includeProofs then
        match ← Inspect.inspectProofInventory projRoot target includeSdk with
        | .ok pj => pure pj
        | .error pe => pure (Lean.Json.mkObj [("error", .str pe)])
      else
        pure .null
    let combined := Lean.Json.mkObj [
      ("ok", .bool checkOk),
      ("executionMode", .str "offline-direct"),
      ("projectRoot", .str projRoot.toString),
      ("target", .str target),
      ("compilation", compPayload),
      ("reachability", reachJson),
      ("proofInventory", proofJson)
    ]
    return mkToolResult combined false

/-! ## JSON-RPC Method Dispatcher & Stdio Transport Loop -/

def handleGatewayMethod (cfg : GatewayConfig) (method : String) (paramsOpt : Option Lean.Json) :
    IO (Except RpcError Lean.Json) := do
  let params := paramsOpt.getD (Lean.Json.mkObj [])
  match method with
  | "initialize" =>
    let instructions :=
      "Lakeport DevTools MCP Gateway (Lean 4.35). " ++
      "Works both with live `lakeport dev` servers and completely offline: " ++
      "(1) Call `lakeport_docs` first to read authoritative Lakeport `.lp`, `.lpcss`, `LakeportRouter`, and `LakeportEffects` specs instead of guessing React/Next APIs; " ++
      "(2) Call `lakeport_index` to discover running `lakeport dev` instances and `lakeport_call` to query live errors, routes, reachability, logs, and proofs; " ++
      "(3) Call `lakeport_check` anytime (online or offline) for `.lp`-mapped compiler diagnostics, cross-module dead-code/reachability analysis, and formal proof/trust inventory."
    return .ok (mkInitializeResult "lakeport-devtools-mcp" instructions paramsOpt true)

  | "notifications/initialized" | "notifications/cancelled" =>
    return .ok (Lean.Json.mkObj [])

  | "ping" =>
    return .ok (Lean.Json.mkObj [])

  | "tools/list" =>
    return .ok <| Lean.Json.mkObj [
      ("tools", .arr (gatewayTools.map ToolDef.toJson))
    ]

  | "tools/call" =>
    let some toolName := getArgStr? params "name" | do
      return .error { code := errInvalidParams, message := "tools/call requires string parameter 'name'" }
    let args := getArgObj params "arguments"
    match toolName with
    | "lakeport_index" => return .ok (← execLakeportIndex cfg args)
    | "lakeport_call"  => return .ok (← execLakeportCall cfg args)
    | "lakeport_docs"  => return .ok (← execLakeportDocs args)
    | "lakeport_check" => return .ok (← execLakeportCheck cfg args)
    | unknown =>
      return .error { code := errInvalidParams, message := s!"Unknown gateway tool: '{unknown}'" }

  | "resources/list" =>
    return .ok <| Lean.Json.mkObj [
      ("resources", .arr (gatewayResources.map ResourceDef.toJson))
    ]

  | "resources/read" =>
    let some uri := getArgStr? params "uri" | do
      return .error { code := errInvalidParams, message := "resources/read requires string parameter 'uri'" }
    match uri with
    | "lakeport://docs/catalog" =>
      match ← Docs.queryDocs none none none 30 with
      | .ok j => return .ok (mkResourceReadResult uri "application/json" (j.pretty 2))
      | .error e => return .error { code := errInternalError, message := e }
    | "lakeport://docs/mcp" =>
      match ← Docs.readDocByPath "docs/mcp.md" 65536 with
      | .ok j =>
        let txt := (j.getObjValAs? String "content").toOption.getD (j.pretty 2)
        return .ok (mkResourceReadResult uri "text/markdown" txt)
      | .error e => return .error { code := errInternalError, message := e }
    | "lakeport://docs/architecture" =>
      match ← Docs.readDocByPath "docs/architecture.md" 65536 with
      | .ok j =>
        let txt := (j.getObjValAs? String "content").toOption.getD (j.pretty 2)
        return .ok (mkResourceReadResult uri "text/markdown" txt)
      | .error e => return .error { code := errInternalError, message := e }
    | "lakeport://dev-servers/active" =>
      let servers ← Registry.scanActiveServers true
      let j := Lean.Json.mkObj [("servers", .arr (servers.map Registry.DevServerEntry.toJson))]
      return .ok (mkResourceReadResult uri "application/json" (j.pretty 2))
    | _ =>
      return .error { code := errInvalidParams, message := s!"Unknown resource URI: '{uri}'" }

  | other =>
    return .error { code := errMethodNotFound, message := s!"Method not found: '{other}'" }

/-- Read one JSON-RPC message from `stdin` (supporting standard MCP newline-delimited JSON
    as well as `Content-Length:` framed JSON-RPC for broad client compatibility).
    Returns `none` on EOF. -/
private partial def readNextStdioPayload (stdin : IO.FS.Stream) : IO (Option String) := do
  let line ← stdin.getLine
  if line.isEmpty then
    return none
  let trimmed := strTrim line
  if trimmed.isEmpty then
    return ← readNextStdioPayload stdin
  if trimmed.toLower.startsWith "content-length:" then
    let lenStr := strTrim (strDrop trimmed 15)
    let some byteLen := lenStr.toNat? | return some line
    -- Consume remaining HTTP-style headers up to empty line
    while true do
      let hl ← stdin.getLine
      if hl.isEmpty || (strTrim hl).isEmpty then
        break
    let bytes ← stdin.read byteLen.toUSize
    return some ((String.fromUTF8? bytes).getD "")
  return some trimmed

/-- Run the `lakeport mcp` stdio JSON-RPC 2.0 server until `stdin` reaches EOF. -/
def runStdioGateway (cfg : GatewayConfig) : IO UInt32 := do
  -- Validate optional `--url` upfront so bare-metal / malformed URLs fail closed on stderr
  if let some u := cfg.defaultMcpUrl then
    if let .error urlErr := Registry.parseHttpUrl u then
      IO.eprintln s!"lakeport mcp: invalid --url: {urlErr}"
      return 2

  let stdin ← IO.getStdin
  let stdout ← IO.getStdout
  while true do
    let payloadOpt ← try
        readNextStdioPayload stdin
      catch e =>
        IO.eprintln s!"lakeport mcp: stdin read error: {e}"
        pure none
    let some rawPayload := payloadOpt | break
    let respOpt ← dispatchPayload rawPayload (handleGatewayMethod cfg)
    if let some respJson := respOpt then
      -- Emit pure single-line JSON-RPC 2.0 frame terminated by `\n` and flush immediately
      stdout.putStr (respJson.compress ++ "\n")
      stdout.flush
  return 0

end LakeportCli.Mcp.Gateway
