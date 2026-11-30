import Std.Data.HashMap
import Std.Data.HashSet
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Project
import LakeportCli.LpTsx
import LakeportCli.Build
import LakeportCli.Reachability

/-!
# `LakeportCli.CheckDaemon` — Warm Check Watcher, Loopback Daemon & `lean --server` Incremental Check

Provides:
1. A persistent `lean --server` LSP worker (`LeanLspSession`) that retains per-declaration
   elaboration snapshots in memory for fast incremental re-elaboration on single-file edits.
2. `lakeport check --watch <project>` and `lakeport check --daemon <project>`: keeps warm
   file-stamp state + `lean --server` worker + loopback HTTP endpoint registered at
   `<project>/.lakeport/check-daemon-<target>.json`.
3. Transparent client reuse (`tryQueryCheckDaemon`) consumed by both `lakeport check` and
   MCP `lakeport_check`.

Gate preservation:
- Default mode preserves ALL check gates (`.lp` precheck, CSS validation, Lean elaboration,
  compiled `.olean` transitive kernel `ProofAudit`, and `.ilean` reachability).
- For warm single-file edits to a leaf/entry module, `lean --server` runs first to catch
  syntax/type/proof/`sorry` errors in sub-second time; on a clean pass, full `.olean` +
  `ProofAudit` + `Reachability` runs unless `--fast` was explicitly requested (in which case
  the skipped gates are explicitly reported in the output).
-/
namespace LakeportCli.CheckDaemon

open LakeportCli.Build

/-! ## 1. Request / Response Types & Skipped-Gate Formatting -/

structure CheckRequest where
  projectDir     : System.FilePath
  target         : String := "web"
  precheck       : Bool := true
  runReachability : Bool := true
  failOnUnused   : Bool := false
  includeDeps    : Bool := false
  excludeSymbols : Array String := #[]
  excludeModules : Array String := #[]
  emitC          : Bool := false
  fastIncremental : Bool := false
  deriving Repr, Inhabited

structure CheckResponse where
  ok          : Bool
  exitCode    : UInt32
  failedPhase : Option String := none
  moduleCount : Nat := 0
  elapsedMs   : Nat := 0
  lines       : Array String := #[]
  diags       : Array Diag := #[]
  summary     : String := ""
  skippedGates : Array String := #[]
  reachabilityJson : Option Lean.Json := none
  usedLeanServer : Bool := false
  deriving Inhabited

def formatSkippedGates (skipped : Array String) : String :=
  if skipped.isEmpty then ""
  else s!", skipped: {", ".intercalate skipped.toList}"

def computeSkippedGates (precheck runReachability fastIncremental : Bool) : Array String := Id.run do
  let mut out : Array String := #[]
  if !precheck then out := out.push "precheck"
  if fastIncremental then out := out.push "olean-proof-audit"
  if !runReachability || fastIncremental then out := out.push "reachability"
  return out

private def fmtMsSecs (ms : Nat) : String :=
  let tenths := (ms + 50) / 100
  s!"{tenths / 10}.{tenths % 10}s"

/-! ## 2. Persistent `lean --server` LSP Incremental Session -/

private structure LeanLspSession where
  proc : IO.Process.Child { stdin := .piped, stdout := .piped, stderr := .null }
  leanPath : String
  cwd : String
  openDocs : Std.HashMap String (Nat × String) := {}

private def writeLspMessage (h : IO.FS.Handle) (j : Lean.Json) : IO Unit := do
  let body := j.compress.toUTF8
  let hdr := s!"Content-Length: {body.size}\r\n\r\n".toUTF8
  h.write hdr
  h.write body
  h.flush

private partial def readExactBytes (h : IO.FS.Handle) (n : Nat) (acc : ByteArray := .empty) : IO (Option ByteArray) := do
  if acc.size >= n then
    return some acc
  let chunk ← h.read (USize.ofNat (n - acc.size))
  if chunk.isEmpty then
    return none
  readExactBytes h n (acc ++ chunk)

private def readLspMessage (h : IO.FS.Handle) : IO (Option Lean.Json) := do
  let mut contentLen : Option Nat := none
  while true do
    let line ← h.getLine
    if line.isEmpty then
      return none
    let trimmed := (line.replace "\r" "").replace "\n" ""
    if trimmed.isEmpty then
      break
    let lower := trimmed.toLower
    if lower.startsWith "content-length:" then
      let val := strTrim (strDrop trimmed "content-length:".length)
      contentLen := val.toNat?
  let some n := contentLen | return none
  let some bytes ← readExactBytes h n | return none
  let some txt := String.fromUTF8? bytes | return none
  match Lean.Json.parse txt with
  | .ok j => return some j
  | .error _ => return none

private def startLeanLspSession (leanPath : String) (cwd : System.FilePath) :
    IO (Except String LeanLspSession) := do
  try
    let envVars ← Toolchain.buildEnv #[("LEAN_PATH", some leanPath)]
    let proc ← IO.Process.spawn {
      cmd := Toolchain.leanBin.toString
      args := #["--server"]
      cwd := some cwd
      env := envVars
      stdin := .piped
      stdout := .piped
      stderr := .null
    }
    let initReq := Lean.Json.mkObj [
      ("jsonrpc", .str "2.0"),
      ("id", .num 1),
      ("method", .str "initialize"),
      ("params", Lean.Json.mkObj [
        ("rootUri", .str ("file://" ++ cwd.toString)),
        ("capabilities", Lean.Json.mkObj [])
      ])
    ]
    writeLspMessage proc.stdin initReq
    let mut gotInit := false
    for _ in [0:128] do
      match ← readLspMessage proc.stdout with
      | none => break
      | some msg =>
        if (msg.getObjValAs? Nat "id").toOption == some 1 then
          gotInit := true
          break
    if !gotInit then
      try proc.kill catch _ => pure ()
      let _ ← try proc.wait catch _ => pure 0
      return .error "lean --server did not answer initialize"
    let initializedNotif := Lean.Json.mkObj [
      ("jsonrpc", .str "2.0"),
      ("method", .str "initialized"),
      ("params", Lean.Json.mkObj [])
    ]
    writeLspMessage proc.stdin initializedNotif
    return .ok { proc, leanPath, cwd := cwd.toString, openDocs := {} }
  catch e =>
    return .error s!"failed to start lean --server: {e}"

private def stopLeanLspSession (sess : LeanLspSession) : IO Unit := do
  try
    writeLspMessage sess.proc.stdin (Lean.Json.mkObj [
      ("jsonrpc", .str "2.0"), ("id", .num 999999), ("method", .str "shutdown"), ("params", .null)
    ])
    writeLspMessage sess.proc.stdin (Lean.Json.mkObj [
      ("jsonrpc", .str "2.0"), ("method", .str "exit"), ("params", .null)
    ])
  catch _ => pure ()
  try sess.proc.kill catch _ => pure ()
  let _ ← try sess.proc.wait catch _ => pure 0

private def checkDocInLeanLsp (sess0 : LeanLspSession) (uri : String) (text : String) :
    IO (Except String (LeanLspSession × Array Lean.Json × Nat)) := do
  let t0 ← Ffi.nowMs
  try
    let (ver, sess1) ← match sess0.openDocs.get? uri with
      | none =>
        let notif := Lean.Json.mkObj [
          ("jsonrpc", .str "2.0"),
          ("method", .str "textDocument/didOpen"),
          ("params", Lean.Json.mkObj [
            ("textDocument", Lean.Json.mkObj [
              ("uri", .str uri),
              ("languageId", .str "lean4"),
              ("version", .num 1),
              ("text", .str text)
            ])
          ])
        ]
        writeLspMessage sess0.proc.stdin notif
        pure (1, { sess0 with openDocs := sess0.openDocs.insert uri (1, text) })
      | some (prevVer, prevText) =>
        if prevText == text then
          -- Re-trigger lightly or return immediately? Send didChange only when changed,
          -- or re-check by bumping version if caller explicitly asked.
          let v := prevVer + 1
          let notif := Lean.Json.mkObj [
            ("jsonrpc", .str "2.0"),
            ("method", .str "textDocument/didChange"),
            ("params", Lean.Json.mkObj [
              ("textDocument", Lean.Json.mkObj [("uri", .str uri), ("version", .num v)]),
              ("contentChanges", .arr #[Lean.Json.mkObj [("text", .str text)]])
            ])
          ]
          writeLspMessage sess0.proc.stdin notif
          pure (v, { sess0 with openDocs := sess0.openDocs.insert uri (v, text) })
        else
          let v := prevVer + 1
          let notif := Lean.Json.mkObj [
            ("jsonrpc", .str "2.0"),
            ("method", .str "textDocument/didChange"),
            ("params", Lean.Json.mkObj [
              ("textDocument", Lean.Json.mkObj [("uri", .str uri), ("version", .num v)]),
              ("contentChanges", .arr #[Lean.Json.mkObj [("text", .str text)]])
            ])
          ]
          writeLspMessage sess0.proc.stdin notif
          pure (v, { sess0 with openDocs := sess0.openDocs.insert uri (v, text) })

    let waitReqId : Nat := 1000 + ver
    let waitReq := Lean.Json.mkObj [
      ("jsonrpc", .str "2.0"),
      ("id", .num waitReqId),
      ("method", .str "textDocument/waitForDiagnostics"),
      ("params", Lean.Json.mkObj [
        ("uri", .str uri),
        ("version", .num ver)
      ])
    ]
    writeLspMessage sess1.proc.stdin waitReq

    let mut latestDiags : Array Lean.Json := #[]
    let mut done := false
    while !done do
      match ← readLspMessage sess1.proc.stdout with
      | none =>
        return .error "lean --server closed stdout unexpectedly"
      | some msg =>
        if (msg.getObjValAs? Nat "id").toOption == some waitReqId then
          done := true
        else
          let meth := (msg.getObjValAs? String "method").toOption.getD ""
          if meth == "textDocument/publishDiagnostics" then
            if let .ok params := msg.getObjVal? "params" then
              let dUri := (params.getObjValAs? String "uri").toOption.getD ""
              let dVer := (params.getObjValAs? Nat "version").toOption
              if dUri == uri && (dVer == some ver || dVer.isNone) then
                if let .ok (.arr ds) := params.getObjVal? "diagnostics" then
                  latestDiags := ds
    let t1 ← Ffi.nowMs
    return .ok (sess1, latestDiags, (t1 - t0).toNat)
  catch e =>
    return .error s!"lean --server IO error: {e}"

/-- Conservative check for keywords that could introduce non-standard axioms or metaprograms
    not caught by `sorry` warnings alone. When present, warm incremental mode always falls
    through to compiled `.olean` + kernel `ProofAudit`. -/
private def containsNonStandardAxiomRisk (src : String) : Bool := Id.run do
  -- Strip line/block comments and string literals minimally.
  let cs := src.toList.toArray
  let n := cs.size
  let mut out : Array Char := Array.mkEmpty n
  let mut i : Nat := 0
  let mut blk : Nat := 0
  let mut inLine := false
  let mut inStr := false
  while i < n do
    let c := cs[i]!
    let nxt : Char := if i + 1 < n then cs[i + 1]! else '\x00'
    if inLine then
      if c == '\n' then inLine := false; out := out.push '\n'
      i := i + 1
    else if blk > 0 then
      if c == '/' && nxt == '-' then blk := blk + 1; i := i + 2
      else if c == '-' && nxt == '/' then blk := blk - 1; i := i + 2
      else
        if c == '\n' then out := out.push '\n'
        i := i + 1
    else if inStr then
      out := out.push ' '
      if c == '\\' && i + 1 < n then i := i + 2
      else
        if c == '"' then inStr := false
        i := i + 1
    else if c == '"' then inStr := true; out := out.push ' '; i := i + 1
    else if c == '-' && nxt == '-' then inLine := true; i := i + 2
    else if c == '/' && nxt == '-' then blk := 1; i := i + 2
    else out := out.push c; i := i + 1
  let clean := String.ofList out.toList
  let tokens : Array String := #[
    "axiom ", "axiom\n", "native_decide", "ofReduceBool", "trustCompiler",
    "macro ", "macro_rules", "elab ", "syntax ", "run_cmd", "implemented_by",
    "extern ", "@[extern", "unsafe "
  ]
  return tokens.any fun tok => (clean.splitOn tok).length > 1

private def mapLspDiagToLakeport (st : PipelineState) (m : Module) (userLineCount : Nat)
    (dJson : Lean.Json) : IO (Option (Diag × Bool)) := do
  let sevNum := (dJson.getObjValAs? Nat "severity").toOption.getD 3
  let msg := (dJson.getObjValAs? String "message").toOption.getD ""
  let isSorryWarn := sevNum == 2 && (
    (msg.splitOn "declaration uses `sorry`").length > 1 ||
    (msg.splitOn "declaration uses 'sorry'").length > 1 ||
    (msg.splitOn "uses `sorry`").length > 1 ||
    (msg.splitOn "uses 'sorry'").length > 1
  )
  if sevNum != 1 && !isSorryWarn then
    return none
  let rangeObj := (dJson.getObjVal? "range").toOption
  let startObj := rangeObj.bind fun r => (r.getObjVal? "start").toOption
  let line0 := startObj.bind (fun s => (s.getObjValAs? Nat "line").toOption) |>.getD 0
  let col0 := startObj.bind (fun s => (s.getObjValAs? Nat "character").toOption) |>.getD 0
  let line1 := line0 + 1
  let isRootSuffix := line1 > userLineCount
  let fileDisp ← if isRootSuffix then pure s!".lakeport/{rootModuleName}.lean" else relDisplay m.source
  let (sl, sc, bindings) :=
    if !isRootSuffix && m.kind == "lp" then
      match st.lpResults.get? m.name with
      | some lpRes =>
        let (ml, mc) := LpTsx.mapPosition0 lpRes.segments line1 col0
        (ml, mc, lpRes.css)
      | none => (line1, col0 + 1, #[])
    else if isRootSuffix then
      (line1 - userLineCount, col0 + 1, #[])
    else
      (line1, col0 + 1, #[])
  if isSorryWarn then
    return some ({
      file := fileDisp
      line := sl
      col := sc
      message := s!"proof admission rejected module {m.name}: {msg} (policy {ProofAudit.admissionPolicyId})"
      code := "proof-admission"
      severity := "error"
    }, true)
  let hint := LpTsx.diagHint msg bindings
  let lines := msg.splitOn "\n"
  let first := lines[0]?.getD ""
  let rest := strDrop msg first.length
  let formatted := first ++ hint ++ (rest.replace "\n" "\n    ")
  return some ({
    file := fileDisp
    line := sl
    col := sc
    message := formatted
    code := "lean"
    severity := "error"
  }, false)

/-- Strip leading `import ...` lines from generated `LakeportAppRoot.lean` so its body can be
    checked inline at the bottom of the entry module's in-memory `lean --server` buffer. -/
private def rootBodyWithoutImports (rootText : String) : String :=
  let bodyLines := (rootText.splitOn "\n").filter fun ln =>
    let t := strTrimStart ln
    !t.startsWith "import "
  "\n".intercalate bodyLines

/-! ## 3. Warm Daemon State & Execution -/

private structure DaemonState where
  projectRoot : System.FilePath
  target : String
  lastModShas : Std.HashMap String String := {}
  lastModDeps : Std.HashMap String (Array String) := {}
  lastCssSha : String := ""
  lastOrder : Array String := #[]
  lspRef : IO.Ref (Option LeanLspSession)
  lspBusyRef : IO.Ref Bool
  lspWarmTaskRef : IO.Ref (Option (Task (Except IO.Error Unit)))
  busyRef : IO.Ref Bool
  stopRef : IO.Ref Bool

private def waitForLspWarm (ds : DaemonState) : IO Unit := do
  if let some t ← ds.lspWarmTaskRef.get then
    ds.lspWarmTaskRef.set none
    let _ ← IO.wait t

private def ensureLspSession (ds : DaemonState) (leanPath : String) (cwd : System.FilePath) :
    IO (Except String LeanLspSession) := do
  if let some sess ← ds.lspRef.get then
    if sess.leanPath == leanPath && sess.cwd == cwd.toString then
      return .ok sess
    else
      stopLeanLspSession sess
      ds.lspRef.set none
  match ← startLeanLspSession leanPath cwd with
  | .ok sess =>
    ds.lspRef.set (some sess)
    return .ok sess
  | .error e => return .error e

private def resetLspSession (ds : DaemonState) : IO Unit := do
  if let some sess ← ds.lspRef.get then
    stopLeanLspSession sess
    ds.lspRef.set none

private def runOneWarmCheck (dsRef : IO.Ref DaemonState) (req : CheckRequest)
    (streamPrint : Bool) : IO CheckResponse := do
  let t0 ← Ffi.nowMs
  let linesRef ← IO.mkRef (#[] : Array String)
  let emit (ln : String) : IO Unit := do
    linesRef.modify (·.push ln)
    if streamPrint then
      IO.println ln
      (← IO.getStdout).flush

  let skippedFull := computeSkippedGates req.precheck req.runReachability false
  let skippedFullNote := formatSkippedGates skippedFull
  let skippedFast := computeSkippedGates req.precheck req.runReachability true
  let skippedFastNote := formatSkippedGates skippedFast

  let st0 ← match ← initPipeline req.projectDir req.target req.precheck false true (emitC := req.emitC) with
    | .ok s => pure s
    | .error e =>
      let t1 ← Ffi.nowMs
      let sum := s!"lakeport check: error: {e}"
      emit sum
      return { ok := false, exitCode := 2, elapsedMs := (t1 - t0).toNat, lines := ← linesRef.get, summary := sum, skippedGates := skippedFull }

  let stPrep ← match ← prepareCheckPipeline st0 with
    | .ok s => pure s
    | .error (.buildFailed diags phase) =>
      let t1 ← Ffi.nowMs
      let errCnt := (diags.filter (·.severity == "error")).size
      let sum := s!"lakeport check: FAILED in {phase} ({errCnt} error(s), {fmtMsSecs (t1 - t0).toNat}{skippedFullNote})"
      emit sum
      return { ok := false, exitCode := 1, failedPhase := some phase, elapsedMs := (t1 - t0).toNat,
               lines := ← linesRef.get, diags, summary := sum, skippedGates := skippedFull }
    | .error e =>
      let t1 ← Ffi.nowMs
      let sum := s!"lakeport check: error: {e}"
      emit sum
      return { ok := false, exitCode := 2, elapsedMs := (t1 - t0).toNat, lines := ← linesRef.get, summary := sum, skippedGates := skippedFull }

  -- Compute current source SHA-256s across all modules in the DAG.
  let mut curShas : Std.HashMap String String := {}
  for name in stPrep.order do
    if let some m := stPrep.allModules.get? name then
      let (root, rel) := preparedModuleSourceLoc stPrep m
      let sha ← Ffi.sha256File (root / rel).toString
      curShas := curShas.insert name sha

  let ds ← dsRef.get
  let mut changedMods : Array String := #[]
  if ds.lastOrder == stPrep.order && ds.lastCssSha == stPrep.bundleCssSha256 then
    for name in stPrep.order do
      if ds.lastModShas.get? name != curShas.get? name then
        changedMods := changedMods.push name

  -- Check if we can use the warm `lean --server` incremental path for a single edited leaf/entry module.
  let mut canTryLsp : Option (String × Module × System.FilePath × String × Bool) := none
  if ds.lastOrder == stPrep.order && changedMods.size == 1 then
    let modName := changedMods[0]!
    if modName != rootModuleName then
      if let some m := stPrep.allModules.get? modName then
        let depsUnchanged := ds.lastModDeps.get? modName == stPrep.deps.get? modName
        let revUsers := stPrep.order.filter fun other =>
          other != modName && (stPrep.deps.getD other #[]).contains modName
        let onlyRootDep := revUsers.isEmpty || (revUsers.size == 1 && revUsers[0]! == rootModuleName)
        let (root, rel) := preparedModuleSourceLoc stPrep m
        let srcPath := root / rel
        let srcText ← IO.FS.readFile srcPath
        let headerInfo ← parseLeanHeaderInfo srcText srcPath.toString
        if depsUnchanged && onlyRootDep && !headerInfo.isModule && !containsNonStandardAxiomRisk srcText then
          -- If a background LSP pre-warm is finishing for this module (or `--fast` is requested),
          -- wait for it to finish cleanly so incremental checking hits the warm snapshot instead of racing!
          if req.fastIncremental || stPrep.app.lakeport.entry == some modName then
            waitForLspWarm ds
          let lspFree := !(← ds.lspBusyRef.get)
          let alreadyWarm ← if lspFree then
            match ← ds.lspRef.get with
            | some s => pure (s.openDocs.contains ("file://" ++ srcPath.toString))
            | none => pure false
          else pure false
          if lspFree && (req.fastIncremental || alreadyWarm) then
            canTryLsp := some (modName, m, srcPath, srcText, revUsers.contains rootModuleName)

  let mut lspUsed := false
  if let some (modName, m, srcPath, srcText, checkInlineRoot) := canTryLsp then
    ds.lspBusyRef.set true
    let lspOutcome ← try
      let oleanBase ← ensureLeanInputs
      let leanPath := s!"{stPrep.oleanDir}:{oleanBase}"
      let cwd := (preparedModuleSourceLoc stPrep m).1
      match ← ensureLspSession ds leanPath cwd with
      | .error _ => pure none
      | .ok sess =>
        let userLineCount := (srcText.splitOn "\n").length
        let fullText ←
          if checkInlineRoot then
            match stPrep.rootMod with
            | some rm =>
              let rText ← IO.FS.readFile rm.source
              pure (srcText ++ "\n" ++ rootBodyWithoutImports rText ++ "\n")
            | none => pure srcText
          else
            pure srcText
        let uri := "file://" ++ srcPath.toString
        match ← checkDocInLeanLsp sess uri fullText with
        | .error _ =>
          resetLspSession ds
          pure none
        | .ok (sessNext, rawDiags, lspMs) =>
          ds.lspRef.set (some sessNext)
          pure (some (userLineCount, rawDiags, lspMs))
    finally
      ds.lspBusyRef.set false
    if let some (userLineCount, rawDiags, lspMs) := lspOutcome then
      lspUsed := true
      let mut mappedDiags : Array Diag := stPrep.diags
      let mut hadError := false
      let mut hadSorry := false
      for dj in rawDiags do
        if let some (d, isSorry) ← mapLspDiagToLakeport stPrep m userLineCount dj then
          mappedDiags := mappedDiags.push d
          hadError := true
          if isSorry then hadSorry := true
      let padName := modName ++ String.ofList (List.replicate (if modName.length < 32 then 32 - modName.length else 1) ' ')
      if hadError then
        let failPhase := if hadSorry then s!"proof-admission ({modName})" else s!"lean ({modName})"
        emit s!"  lean-lsp {padName} {fmtMsSecs lspMs} [FAILED]"
        let t1 ← Ffi.nowMs
        let errCnt := (mappedDiags.filter (·.severity == "error")).size
        let usedSkipped := if req.fastIncremental then skippedFast else skippedFull
        let usedNote := if req.fastIncremental then skippedFastNote else skippedFullNote
        let sum := s!"lakeport check: FAILED in {failPhase} ({errCnt} error(s), {fmtMsSecs (t1 - t0).toNat}{usedNote})"
        emit sum
        return {
          ok := false, exitCode := 1, failedPhase := some failPhase,
          moduleCount := stPrep.order.size, elapsedMs := (t1 - t0).toNat,
          lines := ← linesRef.get, diags := mappedDiags, summary := sum,
          skippedGates := usedSkipped, usedLeanServer := true
        }
      else
        emit s!"  lean-lsp {padName} {fmtMsSecs lspMs} [incremental]"
        if req.fastIncremental then
          let t1 ← Ffi.nowMs
          let sum := s!"lakeport check: ok ({stPrep.order.size} modules, {fmtMsSecs (t1 - t0).toNat}{skippedFastNote})"
          emit sum
          return {
            ok := true, exitCode := 0, moduleCount := stPrep.order.size,
            elapsedMs := (t1 - t0).toNat, lines := ← linesRef.get, diags := mappedDiags,
            summary := sum, skippedGates := skippedFast, usedLeanServer := true
          }

  -- Full-gate compile + kernel ProofAudit + Reachability path!
  -- Stream module progress when printing directly; collect summary cleanly.
  let stForCompile := { stPrep with quiet := !streamPrint }
  let compileRes ← compilePreparedPipeline stForCompile t0
  match compileRes with
  | .error (.buildFailed diags phase) =>
    let t1 ← Ffi.nowMs
    let errCnt := (diags.filter (·.severity == "error")).size
    let sum := s!"lakeport check: FAILED in {phase} ({errCnt} error(s), {fmtMsSecs (t1 - t0).toNat}{skippedFullNote})"
    emit sum
    return {
      ok := false, exitCode := 1, failedPhase := some phase,
      moduleCount := stPrep.order.size, elapsedMs := (t1 - t0).toNat,
      lines := ← linesRef.get, diags, summary := sum, skippedGates := skippedFull,
      usedLeanServer := lspUsed
    }
  | .error e =>
    let t1 ← Ffi.nowMs
    let sum := s!"lakeport check: error: {e}"
    emit sum
    return {
      ok := false, exitCode := 2, elapsedMs := (t1 - t0).toNat,
      lines := ← linesRef.get, summary := sum, skippedGates := skippedFull,
      usedLeanServer := lspUsed
    }
  | .ok stDone =>
    -- Collect compiled module lines for non-stream HTTP callers from `lean` phase JSON.
    if !streamPrint then
      if let some (_, leanPhase) := stDone.phases.find? (·.1 == "lean") then
        if let .ok modsObj := leanPhase.getObjVal? "modules" then
          for name in stDone.order do
            if let .ok row := modsObj.getObjVal? name then
              if (row.getObjValAs? Bool "cached").toOption == some false then
                let secsStr := match row.getObjVal? "seconds" with
                  | .ok v => v.compress
                  | .error _ => "0"
                let padName := name ++ String.ofList (List.replicate (if name.length < 32 then 32 - name.length else 1) ' ')
                linesRef.modify (·.push s!"  lean {padName} {secsStr}s")

    let mut allDiags := stDone.diags
    let mut reachNote := ""
    let mut unusedFound := false
    let mut reachJsonOpt : Option Lean.Json := none
    if req.runReachability then
      let rOpts : Reachability.ReachabilityOptions := {
        target := req.target
        ensureCompiled := false
        includeDeps := req.includeDeps
        excludeSymbols := req.excludeSymbols
        excludeModules := req.excludeModules
      }
      match ← Reachability.analyzeReachability req.projectDir rOpts with
      | .ok (rJson, rDiags) =>
        reachJsonOpt := some rJson
        allDiags := allDiags ++ rDiags
        unusedFound := !rDiags.isEmpty
        if !rDiags.isEmpty then
          let unreachCnt := (((rJson.getObjVal? "summary").toOption).bind fun s =>
            (s.getObjValAs? Nat "unreachableDeclarationCount").toOption).getD 0
          let anchoredCnt := (((rJson.getObjVal? "summary").toOption).bind fun s =>
            (s.getObjValAs? Nat "proofAnchoredRuntimeDeclarationCount").toOption).getD 0
          let orphanCnt := (((rJson.getObjVal? "summary").toOption).bind fun s =>
            (s.getObjValAs? Nat "orphanedTheoremCount").toOption).getD 0
          let remLines := (((rJson.getObjVal? "summary").toOption).bind fun s =>
            (s.getObjValAs? Nat "totalRemovableLines").toOption).getD 0
          reachNote := s!", {unreachCnt} unused + {anchoredCnt} proof-anchored decl(s), {orphanCnt} orphaned theorem(s), {remLines} removable line(s)"
      | .error re =>
        emit s!"lakeport check: reachability warning: {re}"

    -- Update warm daemon snapshot; if upstream modules changed, reset `lean --server` so it reloads fresh `.olean`s.
    let nonEntryChanged := changedMods.any fun cn =>
      cn != rootModuleName && stDone.app.lakeport.entry != some cn
    if nonEntryChanged || ds.lastOrder != stDone.order then
      waitForLspWarm ds
      if !(← ds.lspBusyRef.get) then
        resetLspSession ds

    dsRef.set { ds with
      lastModShas := curShas
      lastModDeps := stDone.deps
      lastCssSha := stDone.bundleCssSha256
      lastOrder := stDone.order
    }

    -- Pre-warm the entry module in `lean --server` if not yet open (so next edit gets instant incremental diagnostics).
    if !(← ds.lspBusyRef.get) then
      if let some entryName := stDone.app.lakeport.entry then
        if let some em := stDone.allModules.get? entryName then
          let (root, rel) := preparedModuleSourceLoc stDone em
          let srcPath := root / rel
          let uri := "file://" ++ srcPath.toString
          let alreadyOpen ← match ← ds.lspRef.get with
            | some s => pure (s.openDocs.contains uri)
            | none => pure false
          if !alreadyOpen then
            let oleanBase ← ensureLeanInputs
            let leanPath := s!"{stDone.oleanDir}:{oleanBase}"
            let srcText ← try IO.FS.readFile srcPath catch _ => pure ""
            if !srcText.isEmpty && !containsNonStandardAxiomRisk srcText then
              let fullText ← match stDone.rootMod with
                | some rm =>
                  let rText ← try IO.FS.readFile rm.source catch _ => pure ""
                  pure (if rText.isEmpty then srcText else srcText ++ "\n" ++ rootBodyWithoutImports rText ++ "\n")
                | none => pure srcText
              ds.lspBusyRef.set true
              -- Warm LSP in background so initial check returns immediately; `lspWarmTaskRef` lets callers wait cleanly!
              let warmTask ← IO.asTask (prio := .dedicated) do
                try
                  match ← ensureLspSession ds leanPath root with
                  | .ok sess =>
                    match ← checkDocInLeanLsp sess uri fullText with
                    | .ok (sessNext, _, _) => ds.lspRef.set (some sessNext)
                    | .error _ => resetLspSession ds
                  | .error _ => pure ()
                finally
                  ds.lspBusyRef.set false
              ds.lspWarmTaskRef.set (some warmTask)

    let t1 ← Ffi.nowMs
    if req.failOnUnused && unusedFound then
      let sum := s!"lakeport check: FAILED (--fail-on-unused: {stDone.order.size} modules{reachNote}, {fmtMsSecs (t1 - t0).toNat}{skippedFullNote})"
      emit sum
      return {
        ok := false, exitCode := 1, failedPhase := some "reachability",
        moduleCount := stDone.order.size, elapsedMs := (t1 - t0).toNat,
        lines := ← linesRef.get, diags := allDiags, summary := sum,
        skippedGates := skippedFull, reachabilityJson := reachJsonOpt, usedLeanServer := lspUsed
      }
    let sum := s!"lakeport check: ok ({stDone.order.size} modules{reachNote}, {fmtMsSecs (t1 - t0).toNat}{skippedFullNote})"
    emit sum
    return {
      ok := true, exitCode := 0, moduleCount := stDone.order.size,
      elapsedMs := (t1 - t0).toNat, lines := ← linesRef.get, diags := allDiags,
      summary := sum, skippedGates := skippedFull, reachabilityJson := reachJsonOpt,
      usedLeanServer := lspUsed
    }

/-! ## 4. File Watcher & Daemon Descriptor / Client -/

private structure WatchStamp where
  mtimeNs : UInt64
  sha256 : String
  deriving BEq, Inhabited

private def isCheckWatchedFile (name : String) : Bool :=
  name.endsWith ".lp" || name.endsWith ".lean" || name.endsWith ".css" ||
  name == "lakefile.toml" || name == "lakeport.json"

private partial def collectCheckWatchFiles (projectDir : System.FilePath) : IO (Array System.FilePath) := do
  let mut out : Array System.FilePath := #[]
  match ← Project.loadPackage projectDir with
  | .error _ => return #[]
  | .ok app =>
    let pkgs := Project.allPackages app
    let rec walk (d : System.FilePath) (acc : Array System.FilePath) : IO (Array System.FilePath) := do
      if !(← d.pathExists) then return acc
      let mut cur := acc
      for e in (← d.readDir) do
        let fn := e.fileName
        if fn == ".lakeport" || fn == "dist" || fn == ".git" || fn == ".lake" || fn == "node_modules" then
          continue
        if ← e.path.isDir then
          cur ← walk e.path cur
        else if isCheckWatchedFile fn then
          cur := cur.push e.path
      return cur
    for pkg in pkgs do
      if pkg.isSdk then continue
      for top in #["lakefile.toml", "lakeport.json"] do
        let fp := pkg.root / top
        if ← fp.pathExists then out := out.push fp
      if let some cssRel := pkg.lakeport.css then
        if !cssRel.isEmpty then
          let cp := pkg.root / cssRel
          if ← cp.pathExists then out := out.push cp
      out ← walk pkg.srcDir out
  return out.qsort fun a b => Toolchain.byteLt a.toString b.toString

private def snapshotWatchFiles (files : Array System.FilePath) (prev : Std.HashMap String WatchStamp) :
    IO (Std.HashMap String WatchStamp × Array String) := do
  let mut next : Std.HashMap String WatchStamp := {}
  let mut changed : Array String := #[]
  for f in files do
    let k := f.toString
    let mt ← Ffi.fileMtimeNs k
    match prev.get? k with
    | some old =>
      if old.mtimeNs == mt && mt != 0 then
        next := next.insert k old
      else
        let h ← Ffi.sha256File k
        next := next.insert k { mtimeNs := mt, sha256 := h }
        if h != old.sha256 then
          changed := changed.push k
    | none =>
      let h ← Ffi.sha256File k
      next := next.insert k { mtimeNs := mt, sha256 := h }
      if !prev.isEmpty then
        changed := changed.push k
  for (oldK, _) in prev.toArray do
    if !next.contains oldK then
      changed := changed.push oldK
  return (next, changed)

def daemonDescriptorPath (projectRoot : System.FilePath) (target : String) : System.FilePath :=
  projectRoot / ".lakeport" / s!"check-daemon-{target}.json"

private def responseToJson (r : CheckResponse) : Lean.Json :=
  Lean.Json.mkObj [
    ("ok", .bool r.ok),
    ("exitCode", .num r.exitCode.toNat),
    ("failedPhase", match r.failedPhase with | some p => .str p | none => .null),
    ("moduleCount", .num r.moduleCount),
    ("elapsedMs", .num r.elapsedMs),
    ("lines", .arr (r.lines.map .str)),
    ("diagnostics", .arr (r.diags.map Diag.toJson)),
    ("summary", .str r.summary),
    ("skippedGates", .arr (r.skippedGates.map .str)),
    ("reachability", r.reachabilityJson.getD .null),
    ("usedLeanServer", .bool r.usedLeanServer)
  ]

private def diagFromJson? (j : Lean.Json) : Option Diag := do
  let file ← (j.getObjValAs? String "file").toOption
  let line ← (j.getObjValAs? Nat "line").toOption
  let col ← (j.getObjValAs? Nat "col").toOption
  let message ← (j.getObjValAs? String "message").toOption
  let code := (j.getObjValAs? String "code").toOption.getD "lakeport"
  let severity := (j.getObjValAs? String "severity").toOption.getD "error"
  return { file, line, col, message, code, severity }

private def responseFromJson? (j : Lean.Json) : Option CheckResponse := do
  let ok ← (j.getObjValAs? Bool "ok").toOption
  let exitCodeNat := (j.getObjValAs? Nat "exitCode").toOption.getD (if ok then 0 else 1)
  let failedPhase := (j.getObjValAs? String "failedPhase").toOption
  let moduleCount := (j.getObjValAs? Nat "moduleCount").toOption.getD 0
  let elapsedMs := (j.getObjValAs? Nat "elapsedMs").toOption.getD 0
  let lines := (j.getObjValAs? (Array String) "lines").toOption.getD #[]
  let summary := (j.getObjValAs? String "summary").toOption.getD ""
  let skippedGates := (j.getObjValAs? (Array String) "skippedGates").toOption.getD #[]
  let usedLeanServer := (j.getObjValAs? Bool "usedLeanServer").toOption.getD false
  let reachabilityJson := match (j.getObjVal? "reachability").toOption with
    | some .null | none => none
    | some v => some v
  let diags := match (j.getObjVal? "diagnostics").toOption with
    | some (.arr xs) => xs.filterMap diagFromJson?
    | _ => #[]
  return {
    ok, exitCode := UInt32.ofNat exitCodeNat, failedPhase, moduleCount, elapsedMs,
    lines, diags, summary, skippedGates, reachabilityJson, usedLeanServer
  }

/-- Try delegating a `CheckRequest` to an already-running local check daemon for `(projectRoot, target)`.
    Returns `none` if no live daemon is running (removing stale descriptors automatically). -/
def tryQueryCheckDaemon (req : CheckRequest) : IO (Option CheckResponse) := do
  let absRoot ← Project.resolvePath req.projectDir
  let descPath := daemonDescriptorPath absRoot req.target
  if !(← descPath.pathExists) then
    return none
  let rawOpt ← try some <$> IO.FS.readFile descPath catch _ => pure none
  let some raw := rawOpt | return none
  let j ← match Lean.Json.parse raw with
    | .ok v => pure v
    | .error _ => return none
  let some pidNat := (j.getObjValAs? Nat "pid").toOption | return none
  let some portNat := (j.getObjValAs? Nat "port").toOption | return none
  let alive ← Ffi.pidAlive (UInt32.ofNat pidNat)
  if !alive then
    try IO.FS.removeFile descPath catch _ => pure ()
    return none
  let body := (Lean.Json.mkObj [
    ("target", .str req.target),
    ("precheck", .bool req.precheck),
    ("runReachability", .bool req.runReachability),
    ("failOnUnused", .bool req.failOnUnused),
    ("includeDeps", .bool req.includeDeps),
    ("excludeSymbols", .arr (req.excludeSymbols.map .str)),
    ("excludeModules", .arr (req.excludeModules.map .str)),
    ("emitC", .bool req.emitC),
    ("fastIncremental", .bool req.fastIncremental)
  ]).compress
  let respOpt ← try
      some <$> Ffi.httpRequest "127.0.0.1" (UInt32.ofNat portNat) "POST" "/_lakeport/check"
        "Content-Type: application/json\r\nAccept: application/json" body 180000
    catch _ => pure none
  let some httpResp := respOpt | return none
  if httpResp.status != 200 then
    return none
  match Lean.Json.parse httpResp.body with
  | .ok rj => return responseFromJson? rj
  | .error _ => return none

/-- Run `lakeport check --watch` (when `watchFiles = true`) or `lakeport check --daemon`:
    executes an initial check, serves loopback HTTP `/_lakeport/check` requests for `lakeport check`
    and MCP `lakeport_check` reuse, and watches project files for incremental rechecks. -/
def runWatchOrDaemon (req : CheckRequest) (watchFiles : Bool := true)
    (stopFlagFile : Option System.FilePath := none) : IO UInt32 := do
  let absRoot ← Project.resolvePath req.projectDir
  let lspRef ← IO.mkRef (none : Option LeanLspSession)
  let lspBusyRef ← IO.mkRef false
  let lspWarmTaskRef ← IO.mkRef (none : Option (Task (Except IO.Error Unit)))
  let busyRef ← IO.mkRef false
  let stopRef ← IO.mkRef false
  let dsRef ← IO.mkRef ({
    projectRoot := absRoot
    target := req.target
    lspRef
    lspBusyRef
    lspWarmTaskRef
    busyRef
    stopRef
  } : DaemonState)

  let reqAbs := { req with projectDir := absRoot }
  let initResp ← runOneWarmCheck dsRef reqAbs true
  for d in initResp.diags do
    IO.eprintln d.format

  let watched0 ← collectCheckWatchFiles absRoot
  let (snap0, _) ← snapshotWatchFiles watched0 {}
  let snapRef ← IO.mkRef snap0
  let descPath := daemonDescriptorPath absRoot req.target
  let serveRoot := absRoot / ".lakeport"
  IO.FS.createDirAll serveRoot

  let pid ← IO.Process.getPID
  let startedAt ← Ffi.utcIso8601
  let onBound : String → IO Unit := fun portStr => do
    let portNat := portStr.toNat?.getD 0
    if portNat > 0 then
      let desc := Lean.Json.mkObj [
        ("schema", .str "lakeport.check-daemon/1"),
        ("pid", .num pid.toNat),
        ("port", .num portNat),
        ("projectRoot", .str absRoot.toString),
        ("target", .str req.target),
        ("watch", .bool watchFiles),
        ("startedAt", .str startedAt)
      ]
      Toolchain.saveJson descPath desc
      let modeLabel := if watchFiles then "watch+daemon" else "daemon"
      IO.println s!"lakeport check ({modeLabel}): listening on 127.0.0.1:{portNat} (watching {watched0.size} file(s), Ctrl+C to stop)"
      (← IO.getStdout).flush

  let onPoll : String → IO String := fun _ => do
    if ← stopRef.get then
      return "__STOP__"
    if let some sf := stopFlagFile then
      if ← sf.pathExists then
        return "__STOP__"
    if !watchFiles then
      return ""
    if ← busyRef.get then
      return ""
    let files ← collectCheckWatchFiles absRoot
    let prevSnap ← snapRef.get
    let (nextSnap, changed) ← snapshotWatchFiles files prevSnap
    snapRef.set nextSnap
    if !changed.isEmpty then
      busyRef.set true
      try
        let relChanged ← changed.mapM fun c => relDisplay (System.FilePath.mk c)
        IO.println s!"\n[watch] changed: {", ".intercalate relChanged.toList}"
        (← IO.getStdout).flush
        let r ← runOneWarmCheck dsRef reqAbs true
        for d in r.diags do
          IO.eprintln d.format
      finally
        busyRef.set false
    return ""

  let onHttp : String → IO String := fun rawReq => do
    let mkHttpResp (status : Nat) (bodyJson : Lean.Json) : String :=
      s!"{status}\napplication/json; charset=utf-8\n{bodyJson.compress}\n"
    match Lean.Json.parse rawReq with
    | .error _ => return mkHttpResp 400 (Lean.Json.mkObj [("error", .str "invalid request")])
    | .ok reqJ =>
      let method := (reqJ.getObjValAs? String "method").toOption.getD "GET"
      let path := (reqJ.getObjValAs? String "path").toOption.getD "/"
      if path == "/_lakeport/check/health" then
        return mkHttpResp 200 (Lean.Json.mkObj [
          ("ok", .bool true), ("pid", .num pid.toNat),
          ("projectRoot", .str absRoot.toString), ("target", .str req.target)
        ])
      else if method == "POST" && path == "/_lakeport/check/shutdown" then
        stopRef.set true
        return mkHttpResp 200 (Lean.Json.mkObj [("ok", .bool true), ("stopping", .bool true)])
      else if method == "POST" && path == "/_lakeport/check" then
        let bodyStr := (reqJ.getObjValAs? String "body").toOption.getD "{}"
        let bj := (Lean.Json.parse bodyStr).toOption.getD (Lean.Json.mkObj [])
        let effReq : CheckRequest := {
          projectDir := absRoot
          target := (bj.getObjValAs? String "target").toOption.getD req.target
          precheck := (bj.getObjValAs? Bool "precheck").toOption.getD req.precheck
          runReachability := (bj.getObjValAs? Bool "runReachability").toOption.getD req.runReachability
          failOnUnused := (bj.getObjValAs? Bool "failOnUnused").toOption.getD req.failOnUnused
          includeDeps := (bj.getObjValAs? Bool "includeDeps").toOption.getD req.includeDeps
          excludeSymbols := (bj.getObjValAs? (Array String) "excludeSymbols").toOption.getD #[]
          excludeModules := (bj.getObjValAs? (Array String) "excludeModules").toOption.getD #[]
          emitC := (bj.getObjValAs? Bool "emitC").toOption.getD req.emitC
          fastIncremental := (bj.getObjValAs? Bool "fastIncremental").toOption.getD req.fastIncremental
        }
        -- Wait briefly if watch loop is mid-check.
        while ← busyRef.get do
          IO.sleep 20
        busyRef.set true
        let resp ← try
            runOneWarmCheck dsRef effReq false
          finally
            busyRef.set false
        -- Refresh file snapshot so watch loop doesn't re-trigger redundantly for already-checked edits.
        let files ← collectCheckWatchFiles absRoot
        let (nextSnap, _) ← snapshotWatchFiles files {}
        snapRef.set nextSnap
        return mkHttpResp 200 (responseToJson resp)
      else
        return mkHttpResp 404 (Lean.Json.mkObj [("error", .str s!"unknown endpoint {method} {path}")])

  try
    Ffi.devServeExt serveRoot.toString "127.0.0.1" 0 0 1 150 "" onBound onPoll onHttp
  finally
    let dsEnd ← dsRef.get
    waitForLspWarm dsEnd
    resetLspSession dsEnd
    try
      if ← descPath.pathExists then IO.FS.removeFile descPath
    catch _ => pure ()
  return 0

end LakeportCli.CheckDaemon
