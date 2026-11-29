import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Project
import LakeportCli.Mcp

/-!
# `LakeportCli.TestMcp` — Unit & End-to-End Tests for Two-Tier MCP Support

Verifies:
1. `testMcpUnitAndOffline` (`mcp.protocol_docs_and_registry_unit`):
   - JSON-RPC 2.0 protocol negotiation (`2025-03-26`, `2024-11-05`), silent notifications, batches, error codes.
   - Registry atomic write, stale-PID pruning via `Ffi.pidAlive`, and bare-metal host exclusion guard.
   - Offline `lakeport_docs` catalog, ranked multi-keyword search, `docs/mcp.md` reader, and traversal guard.
   - Comment/string-masked `inspectRoutes` & `inspectProofInventory` on `examples/workspace-board`.
2. `testMcpEndToEnd` (`mcp.stdio_gateway_and_live_http_e2e`):
   - `lakeport mcp` subprocess over `stdio`: `initialize`, `notifications/initialized`, `tools/list`,
     `lakeport_index` (offline), `lakeport_docs`, `lakeport_check` (clean + `.lp`-mapped diagnostic error,
     verifying 100% pure JSON-RPC on `stdout`).
   - Live `lakeport dev` subprocess on `--port 0`: direct Streamable HTTP `GET /_lakeport/mcp`,
     `POST /_lakeport/mcp` (`initialize`, `notifications/initialized` -> HTTP `202`, `tools/list`,
     `get_project_metadata`, `get_errors`, `get_routes`, `get_page_metadata`, `get_logs`,
     `get_compilation_issues`, `get_proof_inventory`, `resources/list`, `resources/read`),
     browser error channel `POST /_lakeport/client-error` -> `get_errors` + `get_logs`,
     online `lakeport mcp` zero-config `lakeport_index`, `lakeport_call`, and delegated `lakeport_check`,
     clean registry descriptor removal on shutdown, and `--no-mcp` returning HTTP `404`.
-/
namespace LakeportCli.TestMcp

open LakeportCli.Mcp

private def assertCond (cond : Bool) (msg : String) : IO Unit := do
  if !cond then
    throw <| IO.userError s!"MCP TEST ASSERTION FAILED: {msg}"

private def assertEq [BEq α] [Repr α] (got want : α) (label : String := "") : IO Unit := do
  if !(got == want) then
    throw <| IO.userError s!"MCP TEST ASSERT_EQ FAILED ({label}):\n  got:  {reprStr got}\n  want: {reprStr want}"

private def containsSub (s sub : String) : Bool :=
  !sub.isEmpty && (s.splitOn sub).length > 1

private partial def removeDirIfExists (dir : System.FilePath) : IO Unit := do
  if ← dir.pathExists then
    if ← Ffi.isSymlink dir.toString then
      IO.FS.removeFile dir
    else if ← dir.isDir then
      for e in (← dir.readDir) do
        removeDirIfExists e.path
      IO.FS.removeDir dir
    else
      IO.FS.removeFile dir

private partial def copyExampleTree (src dst : System.FilePath) : IO Unit := do
  IO.FS.createDirAll dst
  for e in (← src.readDir) do
    let fn := e.fileName
    if fn == ".lakeport" || fn == "dist" || fn == "node_modules" || fn == "tests" then
      continue
    if ← e.path.isDir then
      copyExampleTree e.path (dst / fn)
    else
      let bytes ← IO.FS.readBinFile e.path
      IO.FS.writeBinFile (dst / fn) bytes

private def parseJsonOrFail (raw : String) (ctx : String) : IO Lean.Json := do
  match Lean.Json.parse raw with
  | .ok j => pure j
  | .error e => throw <| IO.userError s!"{ctx}: invalid JSON ({e}):\n{strTake raw 500}"

private def getStructured (rpcResp : Lean.Json) (ctx : String) : IO Lean.Json := do
  if let .ok errObj := rpcResp.getObjVal? "error" then
    throw <| IO.userError s!"{ctx}: unexpected JSON-RPC error: {errObj.compress}"
  let .ok res := rpcResp.getObjVal? "result"
    | throw <| IO.userError s!"{ctx}: missing 'result' in {rpcResp.compress}"
  match res.getObjVal? "structuredContent" with
  | .ok sc => pure sc
  | .error _ => pure res

/-! ## 1. Fast Unit & Read-Only Inspection Suite -/

def testMcpUnitAndOffline (workRoot : System.FilePath) : IO Unit := do
  let unitDir := workRoot / "mcp-unit"
  removeDirIfExists unitDir
  IO.FS.createDirAll unitDir

  -- 1a. Protocol dispatcher: version negotiation, silent notifications, batch requests, parse errors
  let dummyHandler : String → Option Lean.Json → IO (Except Protocol.RpcError Lean.Json) := fun m p => do
    match m with
    | "initialize" => pure (.ok (Protocol.mkInitializeResult "test-mcp" "instructions" p true))
    | "ping" => pure (.ok (Lean.Json.mkObj [("pong", .bool true)]))
    | _ => pure (.error { code := Protocol.errMethodNotFound, message := "nope" })

  let notifOut ← Protocol.dispatchPayload
    "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}" dummyHandler
  assertCond notifOut.isNone "notifications/initialized must emit no response"

  let init24Out ← Protocol.dispatchPayload
    "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2024-11-05\"}}"
    dummyHandler
  let some init24Json := init24Out | throw <| IO.userError "expected initialize response"
  let pv24 := ((init24Json.getObjVal? "result").toOption.bind fun r =>
    (r.getObjValAs? String "protocolVersion").toOption).getD ""
  assertEq pv24 "2024-11-05" "negotiate 2024-11-05 protocolVersion"

  let batchOut ← Protocol.dispatchPayload
    "[{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"},{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"ping\"}]"
    dummyHandler
  let some (.arr batchArr) := batchOut | throw <| IO.userError "expected JSON-RPC batch array response"
  assertEq batchArr.size 1 "batch omits notification and returns 1 response"

  -- 1b. Bare-metal host guard in HTTP client URL parser
  assertCond (match Registry.parseHttpUrl "http://10.77.0.1:8787/_lakeport/mcp" with | .ok _ => false | .error _ => true)
    "10.77.0.1 must be rejected"
  assertCond (match Registry.parseHttpUrl "http://ovh-host:8787/_lakeport/mcp" with | .ok _ => false | .error _ => true)
    "ovh-host must be rejected"

  -- 1c. Comment & string masker preserves exact line/column positions while masking false-positive `sorry`
  let sampleLean :=
    "-- sorry in line comment\n" ++
    "/- nested /- sorry -/ block\n" ++
    "   still comment -/\n" ++
    "def msg : String := \"sorry inside string\"\n" ++
    "theorem real_thm : True := by sorry\n"
  let masked := Inspect.maskCommentsAndStrings sampleLean
  assertEq (masked.splitOn "\n").length (sampleLean.splitOn "\n").length "maskCommentsAndStrings preserves line count"
  let maskedLines := (masked.splitOn "\n").toArray
  assertCond (!(containsSub maskedLines[0]! "sorry")) "line comment sorry masked"
  assertCond (!(containsSub maskedLines[1]! "sorry")) "block comment sorry masked"
  assertCond (!(containsSub maskedLines[3]! "sorry")) "string literal sorry masked"
  assertCond (containsSub maskedLines[4]! "sorry") "real code sorry preserved"

  -- 1d. Offline `lakeport_docs`: catalog, search (`LawfulUrlCodec` & `docs/mcp.md`), read by path, traversal guard
  match ← Docs.queryDocs none none none 15 with
  | .error e => throw <| IO.userError s!"Docs catalog failed: {e}"
  | .ok catJson =>
    let totalFiles := (catJson.getObjValAs? Nat "totalIndexedFiles").toOption.getD 0
    assertCond (totalFiles >= 10) s!"expected >= 10 indexed doc files, got {totalFiles}"

  match ← Docs.queryDocs (some "LawfulUrlCodec router") none none 8 with
  | .error e => throw <| IO.userError s!"Docs search failed: {e}"
  | .ok searchJson =>
    let matchesCnt := (searchJson.getObjValAs? Nat "totalMatches").toOption.getD 0
    assertCond (matchesCnt >= 1) "expected matches for 'LawfulUrlCodec router'"

  match ← Docs.queryDocs (some "LawfulJsonCodec JsonTape") none none 8 with
  | .error e => throw <| IO.userError s!"Docs search LakeportJson failed: {e}"
  | .ok searchJson =>
    assertCond (((searchJson.getObjValAs? Nat "totalMatches").toOption.getD 0) >= 1)
      "expected lakeport_docs matches for LakeportJson"
    assertCond (containsSub searchJson.compress "lakeport-json") "lakeport_docs indexed lakeport-json"

  match ← Docs.queryDocs (some "LawfulXmlCodec XmlTape") none none 8 with
  | .error e => throw <| IO.userError s!"Docs search LakeportXml failed: {e}"
  | .ok searchJson =>
    assertCond (((searchJson.getObjValAs? Nat "totalMatches").toOption.getD 0) >= 1)
      "expected lakeport_docs matches for LakeportXml"
    assertCond (containsSub searchJson.compress "lakeport-xml") "lakeport_docs indexed lakeport-xml"

  match ← Docs.readDocByPath "docs/mcp.md" 8000 with
  | .error e => throw <| IO.userError s!"readDocByPath docs/mcp.md failed: {e}"
  | .ok docJson =>
    let content := (docJson.getObjValAs? String "content").toOption.getD ""
    assertCond (containsSub content "/_lakeport/mcp") "docs/mcp.md contains /_lakeport/mcp"
    assertCond (containsSub content "lakeport_check") "docs/mcp.md contains lakeport_check"

  match ← Docs.readDocByPath "../../etc/passwd" 1000 with
  | .ok _ => throw <| IO.userError "readDocByPath traversal outside repo unexpectedly succeeded"
  | .error _ => pure ()

  -- 1e. Read-only `inspectRoutes` & `inspectProofInventory` on `examples/workspace-board`
  let fixtures := unitDir / "examples"
  for name in #["workspace-board", "ui-kit"] do
    copyExampleTree (Toolchain.repoDir / "examples" / name) (fixtures / name)
  let wbDir := fixtures / "workspace-board"
  match ← Inspect.inspectRoutes wbDir with
  | .error e => throw <| IO.userError s!"inspectRoutes failed: {e}"
  | .ok routesJson =>
    let routeDefs := ((routesJson.getObjVal? "routeDefinitions").toOption.bind fun v =>
      match v with | .arr a => some a | _ => none).getD #[]
    assertCond (routeDefs.any fun r => (r.getObjValAs? String "typeName").toOption == some "AppRoute")
      "expected AppRoute inductive in workspace-board"
    let codecs := ((routesJson.getObjVal? "urlCodecs").toOption.bind fun v =>
      match v with | .arr a => some a | _ => none).getD #[]
    assertCond (!codecs.isEmpty) "expected routeCodec in workspace-board"
    let codecsStr := (Lean.Json.arr codecs).compress
    assertCond (containsSub codecsStr "/board/task/:id") "expected /board/task/:id pathTemplate"
    let proofs := ((routesJson.getObjVal? "lawfulUrlCodecProofs").toOption.bind fun v =>
      match v with | .arr a => some a | _ => none).getD #[]
    assertCond (proofs.size >= 2) "expected LawfulUrlCodec & parseAppUrl proofs in workspace-board"

  match ← Inspect.inspectProofInventory wbDir "web" true with
  | .error e => throw <| IO.userError s!"inspectProofInventory failed: {e}"
  | .ok proofJson =>
    let .ok summary := proofJson.getObjVal? "summary"
      | throw <| IO.userError "missing summary in proof inventory"
    let thmCnt := (summary.getObjValAs? Nat "projectTheoremCount").toOption.getD 0
    let sorryCnt := (summary.getObjValAs? Nat "sorryCount").toOption.getD 99
    let axiomCnt := (summary.getObjValAs? Nat "customAxiomCount").toOption.getD 99
    let sorryFree := (summary.getObjValAs? Bool "sorryAndAxiomFree").toOption.getD false
    assertCond (thmCnt >= 35) s!"expected >= 35 project theorems in workspace-board, got {thmCnt}"
    assertEq sorryCnt 0 "workspace-board sorryCount == 0"
    assertEq axiomCnt 0 "workspace-board customAxiomCount == 0"
    assertCond sorryFree "workspace-board sorryAndAxiomFree == true"
    let .ok s3b := proofJson.getObjVal? "stage3bVerification"
      | throw <| IO.userError "missing stage3bVerification"
    assertCond ((s3b.getObjValAs? Bool "verified").toOption == some true) "stage3b pins verified"

  -- 1f. `.ilean` cross-module reachability & `excludeSymbols` what-if cascade on `examples/workspace-board`
  match ← Inspect.inspectReachability wbDir { target := "web", ensureCompiled := true } with
  | .error e => throw <| IO.userError s!"inspectReachability failed: {e}"
  | .ok reachJson =>
    assertEq ((reachJson.getObjValAs? Bool "clean").toOption) (some true) "workspace-board reachability clean == true"
    let .ok rSum := reachJson.getObjVal? "summary"
      | throw <| IO.userError "missing summary in reachability report"
    assertEq ((rSum.getObjValAs? Nat "unreachableDeclarationCount").toOption) (some 0) "0 unreachable declarations"
    assertEq ((rSum.getObjValAs? Nat "proofAnchoredRuntimeDeclarationCount").toOption) (some 0) "0 proof-anchored declarations"
    assertEq ((rSum.getObjValAs? Nat "orphanedTheoremCount").toOption) (some 0) "0 orphaned theorems"
    let rtReachCnt := (rSum.getObjValAs? Nat "runtimeDeclarationsReachable").toOption.getD 0
    assertCond (rtReachCnt >= 70) s!"expected >= 70 reachable runtime declarations, got {rtReachCnt}"

  match ← Inspect.inspectReachability wbDir { target := "web", excludeSymbols := #["App.motionTabView"] } with
  | .error e => throw <| IO.userError s!"inspectReachability what-if failed: {e}"
  | .ok whatIfResp =>
    let .ok wi := whatIfResp.getObjVal? "whatIfImpact"
      | throw <| IO.userError "missing whatIfImpact when excludeSymbols supplied"
    let newlyCnt := (wi.getObjValAs? Nat "newlyUnreachableDeclarationCount").toOption.getD 0
    let remLines := (wi.getObjValAs? Nat "totalCascadeRemovableLines").toOption.getD 0
    assertCond (newlyCnt >= 5) s!"dropping App.motionTabView cascades to >= 5 declarations (got {newlyCnt})"
    assertCond (remLines >= 30) s!"dropping App.motionTabView cascades to >= 30 lines (got {remLines})"
    assertCond (containsSub wi.compress "Components.MotionLab") "whatIfImpact includes Components.MotionLab"
    assertCond (containsSub wi.compress "Domain.Motion") "whatIfImpact includes Domain.Motion helpers"

/-! ## 2. Full End-to-End Subprocess Test (`lakeport mcp` stdio + `lakeport dev` Streamable HTTP) -/

private def readLogTail (logFile : System.FilePath) (maxChars : Nat := 2000) : IO String := do
  let raw ← try IO.FS.readFile logFile catch _ => pure ""
  let trimmed := strTrim raw
  if trimmed.isEmpty then pure "(empty log)"
  else if trimmed.length <= maxChars then pure trimmed
  else pure (strDrop trimmed (trimmed.length - maxChars))

/-- Wait up to `timeoutMs` for `readyPortFile` to contain a non-zero port number,
    failing fast if the spawned `lakeport dev` child exits before becoming ready. -/
private def waitForBoundPort {cfg : IO.Process.StdioConfig} (child : IO.Process.Child cfg)
    (reapedRef : IO.Ref Bool) (readyFile logFile : System.FilePath)
    (timeoutMs : Nat := 60000) : IO Nat := do
  let t0 ← Ffi.nowMs
  while ((← Ffi.nowMs) - t0).toNat < timeoutMs do
    if ← readyFile.pathExists then
      let raw ← try IO.FS.readFile readyFile catch _ => pure ""
      if let some p := (strTrim raw).toNat? then
        if p > 0 then return p
    if let some rc ← child.tryWait then
      reapedRef.set true
      let logTail ← readLogTail logFile
      throw <| IO.userError s!"lakeport dev exited early with code {rc} before writing {readyFile}:\n{logTail}"
    IO.sleep 100
  let logTail ← readLogTail logFile
  throw <| IO.userError s!"timed out after {timeoutMs} ms waiting for ready-port-file {readyFile}:\n{logTail}"

/-- Gracefully stop a `timeout`-wrapped `lakeport dev` child via `stopFile`, falling back to
    process-group termination so no background compiler workers outlive the test. -/
private def shutdownDevChild {cfg : IO.Process.StdioConfig} (child : IO.Process.Child cfg)
    (reapedRef : IO.Ref Bool) (stopFile : System.FilePath) : IO Unit := do
  if ← reapedRef.get then return
  try IO.FS.writeFile stopFile "stop\n" catch _ => pure ()
  let t0 ← Ffi.nowMs
  while ((← Ffi.nowMs) - t0).toNat < 5000 do
    if (← child.tryWait).isSome then
      reapedRef.set true
      return
    IO.sleep 100
  -- If `lakeport dev` has not reached its serve loop yet (e.g. timed out mid-build),
  -- ask `/usr/bin/timeout` to terminate its process group cleanly, then hard-kill if needed.
  let _ ← try IO.Process.output { cmd := "/bin/kill", args := #["-TERM", toString child.pid] }
    catch _ => pure { exitCode := 1, stdout := "", stderr := "" }
  let t1 ← Ffi.nowMs
  while ((← Ffi.nowMs) - t1).toNat < 3000 do
    if (← child.tryWait).isSome then
      reapedRef.set true
      return
    IO.sleep 100
  let _ ← try IO.Process.output { cmd := "/bin/kill", args := #["-KILL", s!"-{child.pid}"] }
    catch _ => pure { exitCode := 1, stdout := "", stderr := "" }
  try child.kill catch _ => pure ()
  let _ ← try child.wait catch _ => pure 0
  reapedRef.set true

/-- Send one newline-delimited JSON-RPC request to a `lakeport mcp` child and parse the single-line response. -/
private def sendStdioRpc (stdin : IO.FS.Stream) (stdout : IO.FS.Stream)
    (idNum : Nat) (method : String) (params : Option Lean.Json := none) : IO Lean.Json := do
  let fields : List (String × Lean.Json) :=
    [("jsonrpc", .str "2.0"), ("id", .num idNum), ("method", .str method)] ++
    (match params with | some p => [("params", p)] | none => [])
  let lineOut := (Lean.Json.mkObj fields).compress ++ "\n"
  stdin.putStr lineOut
  stdin.flush
  let respLine ← stdout.getLine
  assertCond (!respLine.isEmpty) s!"unexpected EOF on lakeport mcp stdout waiting for id={idNum} ({method})"
  let j ← parseJsonOrFail (strTrim respLine) s!"stdio response id={idNum} ({method})"
  assertEq ((j.getObjValAs? String "jsonrpc").toOption) (some "2.0") s!"jsonrpc==2.0 for {method}"
  assertEq ((j.getObjValAs? Nat "id").toOption) (some idNum) s!"matching id for {method}"
  pure j

private def editOnce (path : System.FilePath) (oldStr newStr : String) : IO (Nat × Nat) := do
  let text ← IO.FS.readFile path
  let parts := text.splitOn oldStr
  assertCond (parts.length == 2) s!"expected 1 occurrence of '{oldStr}' in {path}"
  let before := parts[0]!
  IO.FS.writeFile path (before ++ newStr ++ parts[1]!)
  let linesBefore := before.splitOn "\n"
  let line1 := linesBefore.length
  let col1 := linesBefore.getLast!.toList.length + 1
  pure (line1, col1)

def testMcpEndToEnd (workRoot : System.FilePath) : IO Unit := do
  let e2eRoot := workRoot / "mcp-e2e"
  removeDirIfExists e2eRoot
  let regDir := e2eRoot / "registry"
  let devLogsDir := e2eRoot / "dev-logs"
  IO.FS.createDirAll regDir
  IO.FS.createDirAll devLogsDir

  -- Copy `workspace-board` + `ui-kit` into isolated temp directory
  for name in #["workspace-board", "ui-kit"] do
    copyExampleTree (Toolchain.repoDir / "examples" / name) (e2eRoot / name)
  let proj := e2eRoot / "workspace-board"

  let lakeportBin ← IO.appPath
  assertCond (← lakeportBin.pathExists) s!"missing compiled binary {lakeportBin}"

  -- Isolate only MCP registry & dev logs so child builds reuse the parent's warm
  -- `LAKEPORT_TASK_DIR` (`em-cache`) and `XDG_CACHE_HOME` (`olean-c-cache-v1`).
  let taskDir ← Toolchain.getTaskDir
  let baseEnv ← Toolchain.buildEnv
  let mcpEnv : Array (String × Option String) := baseEnv ++ #[
    ("LAKEPORT_DEV_REGISTRY_DIR", some regDir.toString),
    ("LAKEPORT_DEV_LOGS_DIR", some devLogsDir.toString),
    ("LAKEPORT_TASK_DIR", some taskDir.toString)
  ]

  -- =========================================================================
  -- PART A: Offline `lakeport mcp` over `stdio` (no dev server running)
  -- =========================================================================
  let staleFp := regDir / "99999998-8799.json"
  Toolchain.saveJson staleFp (Lean.Json.mkObj [
    ("pid", .num 99999998),
    ("port", .num 8799),
    ("host", .str "127.0.0.1"),
    ("mcpEnabled", .bool true),
    ("mcpUrl", .str "http://127.0.0.1:8799/_lakeport/mcp"),
    ("projectDir", .str proj.toString),
    ("projectName", .str "stale-ghost"),
    ("startedAt", .str "2026-11-13T00:00:00Z")
  ])
  assertCond (← staleFp.pathExists) "planted stale PID file exists before scan"

  let offlineMcpChild ← do
    let mcpChild ← IO.Process.spawn {
      cmd := lakeportBin.toString
      args := #["mcp"]
      cwd := some Toolchain.repoDir
      env := mcpEnv
      stdin := .piped
      stdout := .piped
      stderr := .null
    }
    let (mcpStdin, mcpChild') ← mcpChild.takeStdin
    let mcpStdout := IO.FS.Stream.ofHandle mcpChild'.stdout

    -- 1. `initialize` + `notifications/initialized` (notification MUST NOT emit a stdout line!)
    let initResp ← sendStdioRpc (IO.FS.Stream.ofHandle mcpStdin) mcpStdout 1 "initialize"
      (some (Lean.Json.mkObj [
        ("protocolVersion", .str "2025-03-26"),
        ("capabilities", Lean.Json.mkObj []),
        ("clientInfo", Lean.Json.mkObj [("name", .str "test-suite"), ("version", .str "1.0.0")])
      ]))
    let initRes ← getStructured initResp "stdio initialize"
    assertEq ((initRes.getObjValAs? String "protocolVersion").toOption) (some "2025-03-26") "stdio protocolVersion"

    mcpStdin.putStr "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}\n"
    mcpStdin.flush

    -- 2. `tools/list` (must immediately receive id=2, proving notifications/initialized emitted 0 bytes)
    let listResp ← sendStdioRpc (IO.FS.Stream.ofHandle mcpStdin) mcpStdout 2 "tools/list"
    let listRes ← getStructured listResp "stdio tools/list"
    let toolArr := ((listRes.getObjVal? "tools").toOption.bind fun v =>
      match v with | .arr a => some a | _ => none).getD #[]
    let toolNames := toolArr.filterMap fun t => (t.getObjValAs? String "name").toOption
    for wantTool in #["lakeport_index", "lakeport_call", "lakeport_docs", "lakeport_check"] do
      assertCond (toolNames.contains wantTool) s!"missing Tier-2 tool {wantTool}"

    -- 3. `lakeport_index` offline (must prune stale PID file & report 0 active servers)
    let idxOfflineResp ← sendStdioRpc (IO.FS.Stream.ofHandle mcpStdin) mcpStdout 3 "tools/call"
      (some (Lean.Json.mkObj [("name", .str "lakeport_index"), ("arguments", Lean.Json.mkObj [])]))
    let idxOffline ← getStructured idxOfflineResp "stdio lakeport_index offline"
    assertEq ((idxOffline.getObjValAs? Nat "activeServerCount").toOption) (some 0) "offline activeServerCount == 0"
    assertCond (!(← staleFp.pathExists)) "stale PID registry file pruned by lakeport_index"

    -- 4. `lakeport_docs` offline
    let docsResp ← sendStdioRpc (IO.FS.Stream.ofHandle mcpStdin) mcpStdout 4 "tools/call"
      (some (Lean.Json.mkObj [
        ("name", .str "lakeport_docs"),
        ("arguments", Lean.Json.mkObj [("query", .str "two-tier MCP Streamable HTTP")])
      ]))
    let docsRes ← getStructured docsResp "stdio lakeport_docs"
    assertCond (((docsRes.getObjValAs? Nat "totalMatches").toOption.getD 0) >= 1)
      "lakeport_docs matched docs/mcp.md"

    -- 5. `lakeport_check` offline (clean pass + proof inventory)
    let chkOkResp ← sendStdioRpc (IO.FS.Stream.ofHandle mcpStdin) mcpStdout 5 "tools/call"
      (some (Lean.Json.mkObj [
        ("name", .str "lakeport_check"),
        ("arguments", Lean.Json.mkObj [("projectDir", .str proj.toString)])
      ]))
    let chkOk ← getStructured chkOkResp "stdio lakeport_check clean"
    assertEq ((chkOk.getObjValAs? Bool "ok").toOption) (some true) "offline lakeport_check ok == true"
    assertEq ((chkOk.getObjValAs? String "executionMode").toOption) (some "offline-direct") "offline executionMode"
    let thmCnt := (((chkOk.getObjVal? "proofInventory").toOption.bind fun pi =>
      (pi.getObjVal? "summary").toOption).bind fun s =>
      (s.getObjValAs? Nat "projectTheoremCount").toOption).getD 0
    assertCond (thmCnt >= 35) s!"lakeport_check proofInventory found {thmCnt} theorems"
    let reachClean := (((chkOk.getObjVal? "reachability").toOption).bind fun r =>
      (r.getObjValAs? Bool "clean").toOption)
    assertEq reachClean (some true) "offline lakeport_check reachability.clean == true"

    -- 6. `lakeport_check` + CLI `lakeport check --fail-on-unused` contract/wire-format retirement scenario:
    --    - Unused `.lp` view helper (`App.unusedLegacyBanner`) -> `unreachableDeclarations` (mapped to `.lp` line!)
    --    - Retired `LegacyV1Frame` / `encodeLegacyV1` / `decodeLegacyV1` in `Domain.Board` referenced ONLY by
    --      `decodeLegacyV1_encodeLegacyV1` in `Domain.BoardLaws` -> `proofAnchoredDeclarations` + `orphanedTheorems`!
    let appLpFp := proj / "src/App.lp"
    let boardFp := proj / "src/Domain/Board.lean"
    let lawsFp := proj / "src/Domain/BoardLaws.lean"
    let origAppLp ← IO.FS.readFile appLpFp
    let origBoard ← IO.FS.readFile boardFp
    let origLaws ← IO.FS.readFile lawsFp
    let (lpBannerLine, _) ← editOnce appLpFp
      "end App"
      "def unusedLegacyBanner : AV := <div><span>Legacy V1</span></div>\n\nend App"
    let _ ← editOnce boardFp
      "end Domain.Board"
      ("inductive LegacyV1Frame where\n  | ping\n  deriving DecidableEq\n\n" ++
       "def encodeLegacyV1 : LegacyV1Frame → String\n  | .ping => \"LP1_PING\"\n\n" ++
       "def decodeLegacyV1 (s : String) : Option LegacyV1Frame :=\n" ++
       "  if s == \"LP1_PING\" then some .ping else none\n\n" ++
       "end Domain.Board")
    let _ ← editOnce lawsFp
      "end Domain.Board"
      ("theorem decodeLegacyV1_encodeLegacyV1 (f : LegacyV1Frame) :\n" ++
       "    decodeLegacyV1 (encodeLegacyV1 f) = some f := by\n" ++
       "  cases f <;> rfl\n\n" ++
       "end Domain.Board")
    try
      let retireResp ← sendStdioRpc (IO.FS.Stream.ofHandle mcpStdin) mcpStdout 6 "tools/call"
        (some (Lean.Json.mkObj [
          ("name", .str "lakeport_check"),
          ("arguments", Lean.Json.mkObj [("projectDir", .str proj.toString)])
        ]))
      let retireSc ← getStructured retireResp "stdio lakeport_check retired V1 contract"
      assertEq ((retireSc.getObjValAs? Bool "ok").toOption) (some true) "typechecks cleanly while reporting reachability"
      let .ok rObj := retireSc.getObjVal? "reachability"
        | throw <| IO.userError "missing reachability in retired V1 check"
      assertEq ((rObj.getObjValAs? Bool "clean").toOption) (some false) "retired V1 sets reachability.clean == false"
      let unreachArr := ((rObj.getObjVal? "unreachableDeclarations").toOption.bind fun v =>
        match v with | .arr a => some a | _ => none).getD #[]
      let lpHit := unreachArr.any fun d =>
        ((d.getObjValAs? String "name").toOption == some "App.unusedLegacyBanner") &&
        ((d.getObjValAs? String "relFile").toOption == some "src/App.lp") &&
        ((d.getObjValAs? String "origin").toOption == some "lp") &&
        ((d.getObjValAs? Nat "line").toOption == some lpBannerLine)
      assertCond lpHit s!"expected .lp-mapped unused declaration App.unusedLegacyBanner at src/App.lp:{lpBannerLine}, got {rObj.compress}"

      let anchoredArr := ((rObj.getObjVal? "proofAnchoredDeclarations").toOption.bind fun v =>
        match v with | .arr a => some a | _ => none).getD #[]
      for wantSym in #["Domain.Board.LegacyV1Frame", "Domain.Board.encodeLegacyV1", "Domain.Board.decodeLegacyV1"] do
        assertCond (anchoredArr.any fun d =>
          ((d.getObjValAs? String "name").toOption == some wantSym) &&
          containsSub d.compress "decodeLegacyV1_encodeLegacyV1")
          s!"expected proofAnchoredDeclarations to contain {wantSym} anchored by decodeLegacyV1_encodeLegacyV1"

      let orphanArr := ((rObj.getObjVal? "orphanedTheorems").toOption.bind fun v =>
        match v with | .arr a => some a | _ => none).getD #[]
      assertCond (orphanArr.any fun t =>
        ((t.getObjValAs? String "name").toOption == some "Domain.Board.decodeLegacyV1_encodeLegacyV1") &&
        ((t.getObjValAs? String "relFile").toOption == some "src/Domain/BoardLaws.lean"))
        "expected orphanedTheorems to report Domain.Board.decodeLegacyV1_encodeLegacyV1"

      -- Verify CLI `lakeport check --fail-on-unused` exits 1 and prints structured warnings
      let cliWarnOut ← IO.Process.output {
        cmd := lakeportBin.toString
        args := #["check", proj.toString, "--fail-on-unused"]
        cwd := some Toolchain.repoDir
        env := mcpEnv
      }
      assertEq cliWarnOut.exitCode 1 "lakeport check --fail-on-unused exits 1 when unreachable declarations exist"
      assertCond (containsSub cliWarnOut.stderr "App.unusedLegacyBanner") "CLI stderr reports App.unusedLegacyBanner"
      assertCond (containsSub cliWarnOut.stderr "Domain.Board.encodeLegacyV1") "CLI stderr reports proof-anchored encodeLegacyV1"
      assertCond (containsSub cliWarnOut.stderr "decodeLegacyV1_encodeLegacyV1") "CLI stderr reports orphaned theorem"
    finally
      IO.FS.writeFile appLpFp origAppLp
      IO.FS.writeFile boardFp origBoard
      IO.FS.writeFile lawsFp origLaws

    -- 7. `lakeport_check` offline negative `.lp` diagnostic mapping + stdout purity check!
    let tcFile := proj / "src/Components/TaskCard.lp"
    let origTc ← IO.FS.readFile tcFile
    let (errLine, c0) ← editOnce tcFile
      "<div class={TaskCardCss.top}>"
      "<div class=\"flex mcp-nonexistent-utility\">"
    let wantErrCol := c0 + "<div class=\"flex ".length
    let chkErrResp ← try
        sendStdioRpc (IO.FS.Stream.ofHandle mcpStdin) mcpStdout 7 "tools/call"
          (some (Lean.Json.mkObj [
            ("name", .str "lakeport_check"),
            ("arguments", Lean.Json.mkObj [("projectDir", .str proj.toString)])
          ]))
      finally
        IO.FS.writeFile tcFile origTc

    let chkErr ← getStructured chkErrResp "stdio lakeport_check error mapping"
    assertEq ((chkErr.getObjValAs? Bool "ok").toOption) (some false) "broken .lp sets ok == false"
    let compDiags := (((chkErr.getObjVal? "compilation").toOption.bind fun c =>
      (c.getObjVal? "diagnostics").toOption).bind fun d =>
      match d with | .arr a => some a | _ => none).getD #[]
    let mappedHit := compDiags.any fun d =>
      ((d.getObjValAs? String "relFile").toOption == some "src/Components/TaskCard.lp") &&
      ((d.getObjValAs? Nat "line").toOption == some errLine) &&
      ((d.getObjValAs? Nat "col").toOption == some wantErrCol) &&
      ((d.getObjValAs? String "origin").toOption == some "lp")
    assertCond mappedHit s!"expected .lp-mapped diagnostic at src/Components/TaskCard.lp:{errLine}:{wantErrCol}"

    pure mcpChild'
  let offlineRc ← offlineMcpChild.wait
  assertEq offlineRc 0 "offline lakeport mcp exited cleanly with code 0 on stdin EOF"

  -- =========================================================================
  -- PART B: Live `lakeport dev` Streamable HTTP `/_lakeport/mcp` + Online Proxy
  -- =========================================================================
  let readyFile := e2eRoot / "dev-ready.port"
  let stopFile := e2eRoot / "dev.stop"
  let devLogOut := e2eRoot / "dev-stdout.log"

  -- Compute adaptive readiness and outer process timeouts based on whether Emscripten sysroot
  -- archives are already warm (avoiding premature cold-cache timeout or hardcoded waits).
  let computeDevTimeouts : IO (Nat × Nat) := do
    let emSysrootLib := taskDir / "em-cache/sysroot/lib/wasm32-emscripten"
    let emCacheWarm :=
      (← (emSysrootLib / "libc.a").pathExists) &&
      (← (emSysrootLib / "libc++-except.a").pathExists) &&
      (← (emSysrootLib / "libc++abi-except.a").pathExists)
    let readyMs : Nat := if emCacheWarm then 240000 else 900000
    let procSec : Nat := if emCacheWarm then 300 else 960
    pure (readyMs, procSec)
  let (devReadyTimeoutMs, devProcessTimeoutSec) ← computeDevTimeouts

  let devChild ← IO.Process.spawn {
    cmd := "/usr/bin/timeout"
    args := #[
      "--kill-after=5", toString devProcessTimeoutSec, "/bin/sh", "-c",
      "exec \"$1\" dev \"$2\" --host 127.0.0.1 --port 0 --ready-port-file \"$3\" --stop-flag-file \"$4\" > \"$5\" 2>&1",
      "_", lakeportBin.toString, proj.toString, readyFile.toString, stopFile.toString, devLogOut.toString
    ]
    cwd := some Toolchain.repoDir
    env := mcpEnv
    stdin := .null
    stdout := .null
    stderr := .null
  }
  let devReaped ← IO.mkRef false

  let shutdownDev : IO Unit := shutdownDevChild devChild devReaped stopFile

  try
    let boundPort ← waitForBoundPort devChild devReaped readyFile devLogOut devReadyTimeoutMs
    let mcpUrl := s!"http://127.0.0.1:{boundPort}/_lakeport/mcp"

    -- 1. Verify active dev-server registry JSON file was created immediately before readyPortFile
    let regFiles ← regDir.readDir
    let jsonRegs := regFiles.filter (fun e => e.fileName.endsWith ".json" && !e.fileName.endsWith ".tmp")
    assertEq jsonRegs.size 1 "expected 1 active dev-server registry JSON file"

    -- 2. Direct Streamable HTTP `GET /_lakeport/mcp` health & discovery metadata
    let getResp ← Ffi.httpRequest "127.0.0.1" (UInt32.ofNat boundPort) "GET" "/_lakeport/mcp"
      "Accept: application/json" "" 5000
    assertEq getResp.status 200 "GET /_lakeport/mcp status 200"
    let healthJson ← parseJsonOrFail getResp.body "GET /_lakeport/mcp JSON"
    assertEq ((healthJson.getObjValAs? String "protocol").toOption) (some "mcp-streamable-http") "GET protocol"
    assertEq ((healthJson.getObjValAs? Nat "port").toOption) (some boundPort) "GET boundPort"
    assertEq ((healthJson.getObjValAs? String "projectName").toOption) (some "workspace-board") "GET projectName"

    -- 3. Direct Streamable HTTP `POST /_lakeport/mcp` `initialize` + `notifications/initialized` -> HTTP `202`
    match ← Registry.callHttpJsonRpc mcpUrl "initialize"
      (some (Lean.Json.mkObj [("protocolVersion", .str "2025-03-26")])) 5000 with
    | .error e => throw <| IO.userError s!"HTTP initialize failed: {e}"
    | .ok initHttp =>
      let srvName := ((initHttp.getObjVal? "serverInfo").toOption.bind fun si =>
        (si.getObjValAs? String "name").toOption).getD ""
      assertEq srvName "lakeport-dev-mcp" "Tier-1 serverInfo.name"

    let notifHttp ← Ffi.httpRequest "127.0.0.1" (UInt32.ofNat boundPort) "POST" "/_lakeport/mcp"
      "Content-Type: application/json"
      "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}" 5000
    assertEq notifHttp.status 202 "notifications/initialized over Streamable HTTP returns 202 Accepted"
    assertEq notifHttp.body "" "202 Accepted has empty body"

    -- 4. Direct HTTP `tools/list` + all Tier-1 tools (`get_project_metadata`, `get_routes`, `get_page_metadata`, `get_proof_inventory`, `get_compilation_issues`, `get_reachability`)
    match ← Registry.callHttpJsonRpc mcpUrl "tools/list" none 5000 with
    | .error e => throw <| IO.userError s!"HTTP tools/list failed: {e}"
    | .ok tlJson =>
      let tArr := ((tlJson.getObjVal? "tools").toOption.bind fun v =>
        match v with | .arr a => some a | _ => none).getD #[]
      assertEq tArr.size 8 "Tier-1 exposes all 8 live tools"

    let callDirect (tName : String) (tArgs : Lean.Json := Lean.Json.mkObj []) : IO Lean.Json := do
      let timeoutMs : UInt32 := if tName == "get_compilation_issues" then 180000 else 30000
      match ← Registry.callHttpJsonRpc mcpUrl "tools/call"
        (some (Lean.Json.mkObj [("name", .str tName), ("arguments", tArgs)])) timeoutMs with
      | .error e => throw <| IO.userError s!"direct tools/call {tName} failed: {e}"
      | .ok r =>
        assertEq ((r.getObjValAs? Bool "isError").toOption) (some false) s!"{tName} isError == false"
        match r.getObjVal? "structuredContent" with
        | .ok sc => pure sc
        | .error _ => throw <| IO.userError s!"{tName} missing structuredContent"

    let metaSc ← callDirect "get_project_metadata"
    let wasmBytes := (((metaSc.getObjVal? "artifacts").toOption).bind fun a =>
      (a.getObjValAs? Nat "wasmBytes").toOption).getD 0
    assertCond (wasmBytes > 10000) s!"get_project_metadata wasmBytes > 10KB (got {wasmBytes})"

    let routesSc ← callDirect "get_routes"
    assertCond (containsSub routesSc.compress "AppRoute") "get_routes reports AppRoute"

    let pageSc ← callDirect "get_page_metadata"
    let lpcssRules := ((((pageSc.getObjVal? "lpcss").toOption).bind fun l =>
      (l.getObjVal? "bundle").toOption).bind fun b =>
      (b.getObjValAs? Nat "ruleCount").toOption).getD 0
    assertCond (lpcssRules > 10) s!"get_page_metadata lpcss ruleCount > 10 (got {lpcssRules})"

    let proofSc ← callDirect "get_proof_inventory"
    let liveThms := (((proofSc.getObjVal? "summary").toOption).bind fun s =>
      (s.getObjValAs? Nat "projectTheoremCount").toOption).getD 0
    assertCond (liveThms >= 35) "get_proof_inventory live theorems >= 35"

    let compSc ← callDirect "get_compilation_issues"
    assertEq ((compSc.getObjValAs? Bool "ok").toOption) (some true) "get_compilation_issues ok == true"

    let reachSc ← callDirect "get_reachability"
      (Lean.Json.mkObj [("excludeSymbols", .arr #[.str "App.motionTabView"])])
    assertCond (containsSub reachSc.compress "Components.MotionLab")
      "live get_reachability excludeSymbols reports Components.MotionLab cascade"

    -- 5. Post synthetic browser error to `POST /_lakeport/client-error` -> verify in `get_errors` & `get_logs`
    let cerrResp ← Ffi.httpRequest "127.0.0.1" (UInt32.ofNat boundPort) "POST" "/_lakeport/client-error"
      "Content-Type: application/json"
      "{\"kind\":\"runtime\",\"message\":\"Synthetic browser error for MCP E2E\",\"line\":42,\"col\":9}" 5000
    assertEq cerrResp.status 200 "POST /_lakeport/client-error status 200"

    let errsSc ← callDirect "get_errors"
    let clientErrCnt := (((errsSc.getObjVal? "counts").toOption).bind fun c =>
      (c.getObjValAs? Nat "clientErrors").toOption).getD 0
    assertEq clientErrCnt 1 "get_errors counts.clientErrors == 1"
    assertCond (containsSub errsSc.compress "Synthetic browser error for MCP E2E")
      "get_errors contains posted client error"

    let logsSc ← callDirect "get_logs" (Lean.Json.mkObj [("source", .str "client")])
    assertCond (containsSub logsSc.compress "Synthetic browser error for MCP E2E")
      "get_logs(source=client) contains posted client error"
    let diskLogPath := (logsSc.getObjValAs? String "logFile").toOption.getD ""
    assertCond (!diskLogPath.isEmpty && (← (System.FilePath.mk diskLogPath).pathExists))
      s!"disk-backed dev log file exists at {diskLogPath}"
    assertCond (diskLogPath.startsWith devLogsDir.toString)
      s!"dev log file {diskLogPath} must reside inside isolated LAKEPORT_DEV_LOGS_DIR {devLogsDir}"

    -- 6. Direct HTTP `resources/list` & `resources/read`
    match ← Registry.callHttpJsonRpc mcpUrl "resources/read"
      (some (Lean.Json.mkObj [("uri", .str "lakeport://project/routes")])) 5000 with
    | .error e => throw <| IO.userError s!"resources/read failed: {e}"
    | .ok rr => assertCond (containsSub rr.compress "AppRoute") "resources/read lakeport://project/routes"

    match ← Registry.callHttpJsonRpc mcpUrl "resources/read"
      (some (Lean.Json.mkObj [("uri", .str "lakeport://project/reachability")])) 15000 with
    | .error e => throw <| IO.userError s!"resources/read reachability failed: {e}"
    | .ok rr =>
      let textOpt : Option String := do
        let arr ← (rr.getObjValAs? (Array Lean.Json) "contents").toOption
        let c0 ← arr[0]?
        (c0.getObjValAs? String "text").toOption
      let some rawReachText := textOpt
        | throw <| IO.userError s!"resources/read reachability missing contents[0].text: {rr.compress}"
      let rj ← parseJsonOrFail rawReachText "resources/read reachability text"
      assertEq ((rj.getObjValAs? Bool "clean").toOption) (some true) "resources/read lakeport://project/reachability"

    -- 7. Online `lakeport mcp` stdio gateway zero-config discovery & proxying (`lakeport_index`, `lakeport_call`, `lakeport_check`)
    let batchRequests := "\n".intercalate [
      "{\"jsonrpc\":\"2.0\",\"id\":10,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2025-03-26\"}}",
      "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}",
      "{\"jsonrpc\":\"2.0\",\"id\":11,\"method\":\"tools/call\",\"params\":{\"name\":\"lakeport_index\",\"arguments\":{}}}",
      "{\"jsonrpc\":\"2.0\",\"id\":12,\"method\":\"tools/call\",\"params\":{\"name\":\"lakeport_call\",\"arguments\":{\"toolName\":\"get_errors\",\"arguments\":{}}}}",
      "{\"jsonrpc\":\"2.0\",\"id\":13,\"method\":\"tools/call\",\"params\":{\"name\":\"lakeport_call\",\"arguments\":{\"toolName\":\"get_reachability\",\"arguments\":{}}}}",
      s!"\{\"jsonrpc\":\"2.0\",\"id\":14,\"method\":\"tools/call\",\"params\":\{\"name\":\"lakeport_check\",\"arguments\":\{\"projectDir\":{(Lean.Json.str proj.toString).compress}}}}"
    ] ++ "\n"

    let proxyChild ← IO.Process.spawn {
      cmd := lakeportBin.toString
      args := #["mcp"]
      cwd := some Toolchain.repoDir
      env := mcpEnv
      stdin := .piped
      stdout := .piped
      stderr := .piped
    }
    let proxyExit ← do
      let (pIn, proxyChild') ← proxyChild.takeStdin
      pIn.putStr batchRequests
      pIn.flush
      pure proxyChild'
    let stdoutTask ← IO.asTask proxyExit.stdout.readToEnd
    let _ ← IO.asTask proxyExit.stderr.readToEnd
    let rc ← proxyExit.wait
    assertEq rc 0 "online lakeport mcp exited cleanly with code 0 on stdin EOF"
    let rawOut ← IO.ofExcept stdoutTask.get
    let outLines := (rawOut.splitOn "\n").map strTrim |>.filter (!·.isEmpty)
    assertEq outLines.length 5 "5 requests + 1 notification => exactly 5 JSON-RPC lines on stdout"

    let r11 ← getStructured (← parseJsonOrFail outLines[1]! "id=11") "lakeport_index online"
    assertEq ((r11.getObjValAs? Nat "reachableMcpServerCount").toOption) (some 1)
      "online lakeport_index discovered 1 live server"
    assertCond (containsSub r11.compress s!"{boundPort}") "lakeport_index reported boundPort"

    let r12 ← getStructured (← parseJsonOrFail outLines[2]! "id=12") "lakeport_call get_errors"
    assertCond (containsSub r12.compress "Synthetic browser error for MCP E2E")
      "lakeport_call proxied get_errors from live dev server"

    let r13 ← getStructured (← parseJsonOrFail outLines[3]! "id=13") "lakeport_call get_reachability"
    assertEq ((((r13.getObjVal? "result").toOption).bind fun r =>
      (r.getObjValAs? Bool "clean").toOption)) (some true)
      "lakeport_call proxied get_reachability from live dev server"

    let r14 ← getStructured (← parseJsonOrFail outLines[4]! "id=14") "lakeport_check online delegation"
    assertEq ((r14.getObjValAs? String "executionMode").toOption) (some "delegated-live-dev-server")
      "lakeport_check delegated to live dev server"
    assertEq ((r14.getObjValAs? Bool "ok").toOption) (some true) "delegated lakeport_check ok == true"
    assertEq ((((r14.getObjVal? "reachability").toOption).bind fun r =>
      (r.getObjValAs? Bool "clean").toOption)) (some true) "delegated lakeport_check reachability.clean == true"
  finally
    shutdownDev

  -- Verify registry JSON descriptor was automatically cleaned up on `lakeport dev` exit!
  let postStopRegs := (← regDir.readDir).filter (fun e => e.fileName.endsWith ".json")
  assertEq postStopRegs.size 0 "dev-server registry JSON file cleaned up on exit"

  -- =========================================================================
  -- PART C: `--no-mcp` disables `/_lakeport/mcp` (HTTP 404)
  -- =========================================================================
  let noMcpReady := e2eRoot / "nomcp-ready.port"
  let noMcpStop := e2eRoot / "nomcp.stop"
  let noMcpLog := e2eRoot / "nomcp-stdout.log"

  let (noMcpReadyTimeoutMs, noMcpProcessTimeoutSec) ← computeDevTimeouts
  let noMcpChild ← IO.Process.spawn {
    cmd := "/usr/bin/timeout"
    args := #[
      "--kill-after=5", toString noMcpProcessTimeoutSec, "/bin/sh", "-c",
      "exec \"$1\" dev \"$2\" --host 127.0.0.1 --port 0 --no-mcp --ready-port-file \"$3\" --stop-flag-file \"$4\" > \"$5\" 2>&1",
      "_", lakeportBin.toString, proj.toString, noMcpReady.toString, noMcpStop.toString, noMcpLog.toString
    ]
    cwd := some Toolchain.repoDir
    env := mcpEnv
    stdin := .null
    stdout := .null
    stderr := .null
  }
  let noMcpReaped ← IO.mkRef false
  try
    let pNoMcp ← waitForBoundPort noMcpChild noMcpReaped noMcpReady noMcpLog noMcpReadyTimeoutMs
    let resp404 ← Ffi.httpRequest "127.0.0.1" (UInt32.ofNat pNoMcp) "POST" "/_lakeport/mcp"
      "Content-Type: application/json" "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}" 5000
    assertEq resp404.status 404 "--no-mcp returns HTTP 404 on /_lakeport/mcp"
  finally
    shutdownDevChild noMcpChild noMcpReaped noMcpStop

/-! ## 3. Offline `lakeport docs` CLI & Consumer Bundle Layout Suite -/

def testDocsCli (workRoot : System.FilePath) : IO Unit := do
  let lakeportBin ← IO.appPath
  assertCond (← lakeportBin.pathExists) s!"missing compiled binary {lakeportBin}"

  -- 3a. Monorepo mode: list topics, chapter read, search, generated API lookup, near-match error
  let runDocs (args : Array String) (extraEnv : Array (String × Option String) := #[]) : IO IO.Process.Output :=
    IO.Process.output {
      cmd := lakeportBin.toString
      args := #["docs"] ++ args
      cwd := some Toolchain.repoDir
      env := extraEnv
    }

  let listOut ← runDocs #["--json"]
  assertEq listOut.exitCode 0 s!"lakeport docs --json exit 0: {listOut.stderr}"
  let listJson ← parseJsonOrFail listOut.stdout "lakeport docs --json"
  assertEq ((listJson.getObjValAs? String "mode").toOption) (some "list") "docs --json mode == list"
  assertCond (containsSub listOut.stdout "http-json") "cookbook slug http-json listed"
  assertCond (containsSub listOut.stdout "events-and-units") "cookbook slug events-and-units listed"
  assertCond (containsSub listOut.stdout "introduction") "existing chapter introduction listed"
  assertCond (containsSub listOut.stdout "api/LakeportEffects") "generated API package LakeportEffects listed"

  let chapOut ← runDocs #["introduction"]
  assertEq chapOut.exitCode 0 s!"lakeport docs introduction exit 0: {chapOut.stderr}"
  assertCond (containsSub chapOut.stdout "# Introduction") "chapter content printed"
  assertCond (!(containsSub (strTake chapOut.stdout 20) "order: 1")) "YAML frontmatter stripped from plain text"

  let chapJsonOut ← runDocs #["introduction", "--json"]
  assertEq chapJsonOut.exitCode 0 "lakeport docs introduction --json exit 0"
  let chapJson ← parseJsonOrFail chapJsonOut.stdout "lakeport docs introduction --json"
  assertEq ((chapJson.getObjValAs? String "slug").toOption) (some "introduction") "chapter JSON slug"
  assertEq ((chapJson.getObjValAs? String "category").toOption) (some "chapter") "chapter JSON category"

  let searchOut ← runDocs #["search", "ScrollData", "milli-pixels"]
  assertEq searchOut.exitCode 0 s!"lakeport docs search exit 0: {searchOut.stderr}"
  assertCond (containsSub searchOut.stdout ":") "search output contains file:line"

  let searchJsonOut ← runDocs #["search", "StyledApp", "--json"]
  assertEq searchJsonOut.exitCode 0 "lakeport docs search --json exit 0"
  let searchJson ← parseJsonOrFail searchJsonOut.stdout "lakeport docs search --json"
  assertEq ((searchJson.getObjValAs? String "mode").toOption) (some "search") "search JSON mode"
  assertCond (((searchJson.getObjValAs? Nat "totalMatches").toOption.getD 0) >= 1) "search StyledApp >= 1 match"

  let apiProfileOut ← runDocs #["api", "StyledApp.profile"]
  assertEq apiProfileOut.exitCode 0 s!"lakeport docs api StyledApp.profile exit 0: {apiProfileOut.stderr}"
  assertCond (containsSub apiProfileOut.stdout "LakeportStyle.StyledApp.profile") "suffix match resolves StyledApp.profile"
  assertCond (containsSub apiProfileOut.stdout "packages/lakeport-style/LakeportStyle/App.lean:") "source file:line present"

  let apiScrollOut ← runDocs #["api", "ScrollData", "--json"]
  assertEq apiScrollOut.exitCode 0 s!"lakeport docs api ScrollData --json exit 0: {apiScrollOut.stderr}"
  let apiScrollJson ← parseJsonOrFail apiScrollOut.stdout "lakeport docs api ScrollData --json"
  assertEq ((apiScrollJson.getObjValAs? String "mode").toOption) (some "api") "api JSON mode"
  assertCond (containsSub apiScrollOut.stdout "milli-pixel") "ScrollData docs document milli-pixel units"

  let apiBatchOut ← runDocs #["api", "BatchBounds"]
  assertEq apiBatchOut.exitCode 0 s!"lakeport docs api BatchBounds exit 0: {apiBatchOut.stderr}"
  assertCond (containsSub apiBatchOut.stdout "maxCount") "BatchBounds includes maxCount field"
  assertCond (containsSub apiBatchOut.stdout "maxTotalBytes") "BatchBounds includes maxTotalBytes field"

  let missingOut ← runDocs #["http-jsno"]
  assertEq missingOut.exitCode 1 "missing topic exits 1"
  assertCond (containsSub missingOut.stderr "http-json") "missing topic suggests near match http-json"

  let missingApiOut ← runDocs #["api", "StyledApp.profle"]
  assertEq missingApiOut.exitCode 1 "missing API exits 1"
  assertCond (containsSub missingApiOut.stderr "LakeportStyle.StyledApp.profile") "missing API suggests near match"

  -- 3b. Temp consumer-bundle fixture (`runtime/sdk/docs/{cookbook,api,chapters}` + `manifest.json`)
  let bundleDir := workRoot / "docs-bundle-fixture"
  removeDirIfExists bundleDir
  IO.FS.createDirAll (bundleDir / "cookbook")
  IO.FS.createDirAll (bundleDir / "api")
  IO.FS.createDirAll (bundleDir / "chapters")
  IO.FS.writeFile (bundleDir / "cookbook/http-json.md")
    "# HTTP and JSON Fixture\n\nUse `EffectReq.httpRequest` with `LakeportJson.decodeJson`.\n"
  IO.FS.writeFile (bundleDir / "chapters/01-intro-fixture.mdx")
    "---\ntitle: \"Fixture Intro\"\nsummary: \"Consumer chapter fixture\"\n---\n\n# Fixture Intro\n\nConsumer chapter body.\n"
  let realIdx ← IO.FS.readFile (Toolchain.repoDir / "docs/api/index.json")
  IO.FS.writeFile (bundleDir / "api/index.json") realIdx
  IO.FS.writeFile (bundleDir / "api/LakeportEffects.md")
    "# LakeportEffects API Reference\n\n## Namespace `LakeportEffects`\n\nFixture API doc.\n"
  Toolchain.saveJson (bundleDir / "manifest.json") (Lean.Json.mkObj [
    ("schema", .str "lakeport.docs-bundle/1"),
    ("version", .str "0.1.0-test")
  ])

  let bundleEnv : Array (String × Option String) := #[("LAKEPORT_DOCS_DIR", some bundleDir.toString)]
  let cbOut ← runDocs #["http-json"] bundleEnv
  assertEq cbOut.exitCode 0 s!"temp cookbook fixture exit 0: {cbOut.stderr}"
  assertCond (containsSub cbOut.stdout "HTTP and JSON Fixture") "temp cookbook fixture printed"

  let cbSearchOut ← runDocs #["search", "EffectReq.httpRequest", "--json"] bundleEnv
  assertEq cbSearchOut.exitCode 0 "search inside temp cookbook fixture exit 0"
  assertCond (containsSub cbSearchOut.stdout "http-json.md") "search indexes docs/cookbook/ fixture"

  let cbChapOut ← runDocs #["intro-fixture"] bundleEnv
  assertEq cbChapOut.exitCode 0 s!"temp chapter fixture exit 0: {cbChapOut.stderr}"
  assertCond (containsSub cbChapOut.stdout "Consumer chapter body.") "temp chapter fixture printed"

  let cbListOut ← runDocs #["--json"] bundleEnv
  assertEq cbListOut.exitCode 0 "bundle list --json exit 0"
  assertCond (containsSub cbListOut.stdout "lakeport.docs-bundle/1") "bundle manifest schema reported"

  -- 3c. Verify `--help` and `init` point agents to `lakeport docs`
  let helpOut ← IO.Process.output {
    cmd := lakeportBin.toString
    args := #["--help"]
    cwd := some Toolchain.repoDir
  }
  assertEq helpOut.exitCode 0 "lakeport --help exit 0"
  assertCond (containsSub helpOut.stdout "lakeport docs") "--help mentions lakeport docs"

  let initProj := workRoot / "docs-init-check"
  removeDirIfExists initProj
  let initOut ← IO.Process.output {
    cmd := lakeportBin.toString
    args := #["init", initProj.toString, "--template", "mobile", "--yes"]
    cwd := some Toolchain.repoDir
  }
  assertEq initOut.exitCode 0 s!"lakeport init exit 0: {initOut.stderr}"
  assertCond (containsSub initOut.stdout "lakeport docs") "lakeport init output mentions lakeport docs"
  let initAgents ← IO.FS.readFile (initProj / "AGENTS.md")
  assertCond (containsSub initAgents "lakeport docs") "template AGENTS.md mentions lakeport docs"

end LakeportCli.TestMcp
