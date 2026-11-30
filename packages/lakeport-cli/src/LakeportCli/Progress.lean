import Lean.Data.Json
import Std.Sync.Mutex
import LakeportCli.Ffi
import LakeportCli.Types

/-!
# `LakeportCli.Progress` — Live Phase Lines, Subprocess Heartbeats & NDJSON Progress Stream

Provides:
1. Human-readable phase start lines (`▶ <phase> …`) and periodic subprocess heartbeats
   (`… <phase> 10s (<tool> running)`) flushed immediately to `stdout`.
2. Structured NDJSON progress events (`--progress=json` / `LAKEPORT_PROGRESS=json`)
   conforming to schema `lakeport.progress/1`, flushed line-by-line to `stderr`.
3. Concurrent heartbeat ticking via a dedicated OS thread (`IO.asTask (prio := .dedicated)`)
   around blocking subprocesses and parallel batches, with guaranteed task settlement
   on every normal and error exit path.
-/

namespace LakeportCli.Progress

def schemaId : String := "lakeport.progress/1"
def schemaVersion : Nat := 1
def defaultHeartbeatMs : Nat := 10000

inductive ProgressMode where
  | text
  | json
  deriving Repr, Inhabited, BEq, DecidableEq

def parseProgressMode? (raw : String) : Option ProgressMode :=
  match (strTrim raw).toLower with
  | "" | "text" => some .text
  | "json" => some .json
  | _ => none

def resolveMode (flagOpt : Option ProgressMode) : IO (Except String ProgressMode) := do
  match flagOpt with
  | some m => return .ok m
  | none =>
    match ← IO.getEnv "LAKEPORT_PROGRESS" with
    | none => return .ok .text
    | some raw =>
      match parseProgressMode? raw with
      | some m => return .ok m
      | none => return .error s!"invalid LAKEPORT_PROGRESS='{raw}' (expected text|json)"

def resolveHeartbeatIntervalMs : IO Nat := do
  match ← IO.getEnv "LAKEPORT_HEARTBEAT_MS" with
  | none => return defaultHeartbeatMs
  | some raw =>
    let trimmed := strTrim raw
    if trimmed.isEmpty then
      return defaultHeartbeatMs
    match trimmed.toNat? with
    | some 0 => return 0
    | some n => return Nat.max 50 n
    | none => return defaultHeartbeatMs

/-- Convert Gregorian civil date `(y, m, d)` (for `y ≥ 1970`) to days since 1970-01-01
    using Howard Hinnant's exact civil-to-days formula. -/
def daysFromCivil (y m d : Nat) : Nat :=
  if y < 1970 || m == 0 || m > 12 || d == 0 || d > 31 then 0
  else
    let y' := if m <= 2 then y - 1 else y
    let era := y' / 400
    let yoe := y' - era * 400
    let mp := if m > 2 then m - 3 else m + 9
    let doy := (153 * mp + 2) / 5 + d - 1
    let doe := yoe * 365 + yoe / 4 - yoe / 100 + doy
    let total := era * 146097 + doe
    if total >= 719468 then total - 719468 else 0

/-- Parse `YYYY-MM-DDTHH:MM:SS.ffffff+00:00` (from `Ffi.utcIso8601`) into Unix epoch milliseconds. -/
def parseUtcIso8601Ms (iso : String) : Nat := Id.run do
  let parts := iso.splitOn "T"
  if parts.length < 2 then return 0
  let dateParts := parts[0]!.splitOn "-"
  if dateParts.length < 3 then return 0
  let some y := dateParts[0]!.toNat? | return 0
  let some mo := dateParts[1]!.toNat? | return 0
  let some da := dateParts[2]!.toNat? | return 0
  let timeRaw := parts[1]!
  let timeCore := (timeRaw.splitOn "+")[0]!
  let timeCore := (timeCore.splitOn "Z")[0]!
  let fracSplit := timeCore.splitOn "."
  let hmsParts := fracSplit[0]!.splitOn ":"
  if hmsParts.length < 3 then return 0
  let some hh := hmsParts[0]!.toNat? | return 0
  let some mm := hmsParts[1]!.toNat? | return 0
  let some ss := hmsParts[2]!.toNat? | return 0
  let ms : Nat :=
    if fracSplit.length >= 2 then
      let padded := fracSplit[1]! ++ "000"
      (strTake padded 3).toNat?.getD 0
    else 0
  let days := daysFromCivil y mo da
  let secs := days * 86400 + hh * 3600 + mm * 60 + ss
  return secs * 1000 + ms

structure OpenPhase where
  name : String
  startMonoMs : UInt64
  deriving Inhabited

structure ActiveSubprocess where
  phase : String
  name : String
  detail : String
  startMonoMs : UInt64
  deriving Inhabited

structure SessionState where
  active : Bool := false
  mode : ProgressMode := .text
  quiet : Bool := false
  command : String := ""
  target : String := ""
  startMonoMs : UInt64 := 0
  epochAnchorMs : Nat := 0
  heartbeatMs : Nat := defaultHeartbeatMs
  openPhases : Array OpenPhase := #[]
  activeSubprocesses : Array ActiveSubprocess := #[]
  tickerRunning : Bool := false
  doneEmitted : Bool := false
  capturedJson : Option (IO.Ref (Array String)) := none
  capturedText : Option (IO.Ref (Array String)) := none
  deriving Inhabited

private initialize sessionMutex : Std.Mutex SessionState ← Std.Mutex.new {}

private def emitStdoutLocked (st : SessionState) (line : String) : IO Unit := do
  match st.capturedText with
  | some ref => ref.modify (·.push line)
  | none =>
    IO.println line
    (← IO.getStdout).flush

private def emitStderrJsonLocked (st : SessionState) (j : Lean.Json) : IO Unit := do
  let line := j.compress
  match st.capturedJson with
  | some ref => ref.modify (·.push line)
  | none =>
    IO.eprintln line
    (← IO.getStderr).flush

private def computeTimestamps (st : SessionState) (nowMs : UInt64) : Nat × Nat :=
  let elapsed := if nowMs >= st.startMonoMs then (nowMs - st.startMonoMs).toNat else 0
  let ts := st.epochAnchorMs + elapsed
  (elapsed, ts)

private def mkEventJson (st : SessionState) (eventName phase : String) (nowMs : UInt64)
    (extra : List (String × Lean.Json)) : Lean.Json :=
  let (elapsedMs, tsMs) := computeTimestamps st nowMs
  Lean.Json.mkObj ([
    ("v", .num schemaVersion),
    ("schema", .str schemaId),
    ("event", .str eventName),
    ("phase", .str phase),
    ("elapsed_ms", .num elapsedMs),
    ("ts_ms", .num tsMs)
  ] ++ extra)

def isActive : IO Bool :=
  sessionMutex.atomically do return (← get).active

def isJsonMode : IO Bool :=
  sessionMutex.atomically do
    let st ← get
    return st.active && st.mode == .json

def isQuiet : IO Bool :=
  sessionMutex.atomically do return (← get).quiet

def currentPhaseOr (fallback : String) : IO String :=
  sessionMutex.atomically do
    let st ← get
    match st.openPhases.back? with
    | some p => return p.name
    | none => return fallback

/-- Write a human line to stdout and immediately flush it (when not quiet). -/
def printlnFlushed (msg : String) : IO Unit :=
  sessionMutex.atomically do
    let st ← get
    if !st.quiet then
      emitStdoutLocked st msg

/-- Begin a progress session (used by CLI subcommands and unit tests). -/
def beginSession (command : String) (target : String := "") (mode : ProgressMode := .text)
    (quiet : Bool := false) (heartbeatMsOpt : Option Nat := none)
    (capturedJson : Option (IO.Ref (Array String)) := none)
    (capturedText : Option (IO.Ref (Array String)) := none) : IO Unit := do
  let mono0 ← Ffi.nowMs
  let epoch0 := parseUtcIso8601Ms (← Ffi.utcIso8601)
  let hbMs ← match heartbeatMsOpt with
    | some n => pure n
    | none => resolveHeartbeatIntervalMs
  sessionMutex.atomically do
    set ({
      active := true
      mode
      quiet
      command
      target
      startMonoMs := mono0
      epochAnchorMs := epoch0
      heartbeatMs := hbMs
      openPhases := #[]
      activeSubprocesses := #[]
      tickerRunning := false
      doneEmitted := false
      capturedJson
      capturedText
    } : SessionState)

/-- End the current progress session and reset state. -/
def endSession : IO Unit :=
  sessionMutex.atomically do
    set ({} : SessionState)

/-- Run `act` inside a scoped progress session, restoring the previous session state on exit. -/
def withSession {α : Type} (command : String) (target : String := "") (mode : ProgressMode := .text)
    (quiet : Bool := false) (heartbeatMsOpt : Option Nat := none)
    (capturedJson : Option (IO.Ref (Array String)) := none)
    (capturedText : Option (IO.Ref (Array String)) := none)
    (act : IO α) : IO α := do
  let prev ← sessionMutex.atomically get
  beginSession command target mode quiet heartbeatMsOpt capturedJson capturedText
  try
    let res ← act
    sessionMutex.atomically (set prev)
    return res
  catch e =>
    sessionMutex.atomically (set prev)
    throw e

/-- If no CLI session is active (e.g. direct library call from `DevServer` or tests),
    apply `quiet` so background callers do not print unexpected phase lines. -/
def configureInactiveQuiet (quiet : Bool) : IO Unit :=
  sessionMutex.atomically do
    let st ← get
    if !st.active then
      set { st with quiet }

/-- Format the human-readable phase start line (`▶ <phase> …`). -/
def formatPhaseStartLine (phase : String) (detail : String := "") (hint : String := "") : String :=
  let dtl := if detail.isEmpty then "" else s!" ({detail})"
  let hnt := if hint.isEmpty then "" else s!" [{hint}]"
  s!"▶ {phase}{dtl} …{hnt}"

/-- Format the human-readable heartbeat line (`… <phase> 40s (em++ running)`). -/
def formatHeartbeatLine (phase : String) (elapsedMs : Nat) (subprocess : String) (detail : String := "") : String :=
  let dur := if elapsedMs >= 1000 then s!"{elapsedMs / 1000}s" else s!"{elapsedMs}ms"
  let proc := if detail.isEmpty then s!"({subprocess} running)" else s!"({subprocess} running: {detail})"
  s!"… {phase} {dur} {proc}"

/-- Emit a phase start line (`▶ ...`) on stdout and `phase_start` NDJSON on stderr (in json mode). -/
def phaseStart (phase : String) (detail : String := "") (hint : String := "") : IO Unit := do
  let now ← Ffi.nowMs
  sessionMutex.atomically do
    let st ← get
    let st' :=
      if st.active then
        { st with openPhases := st.openPhases.push { name := phase, startMonoMs := now } }
      else
        st
    set st'
    if !st'.quiet then
      emitStdoutLocked st' (formatPhaseStartLine phase detail hint)
    if st'.active && st'.mode == .json then
      let mut extra : List (String × Lean.Json) := []
      if !detail.isEmpty then extra := extra ++ [("detail", .str detail)]
      if !hint.isEmpty then extra := extra ++ [("hint", .str hint)]
      emitStderrJsonLocked st' (mkEventJson st' "phase_start" phase now extra)

private def popPhase (phases : Array OpenPhase) (phase : String) : (Option OpenPhase × Array OpenPhase) := Id.run do
  let mut idxOpt : Option Nat := none
  for i in [0:phases.size] do
    let rev := phases.size - 1 - i
    if phases[rev]!.name == phase then
      idxOpt := some rev
      break
  match idxOpt with
  | none => (none, phases)
  | some idx =>
    let popped := phases[idx]!
    let rest := phases.extract 0 idx ++ phases.extract (idx + 1) phases.size
    (some popped, rest)

/-- Emit `phase_end` NDJSON on stderr (in json mode) and pop `phase` from the open-phase stack. -/
def phaseEnd (phase : String) (ok : Bool) (durationMs : Nat) (detail : String := "") : IO Unit := do
  let now ← Ffi.nowMs
  sessionMutex.atomically do
    let st ← get
    if !st.active then return ()
    let (poppedOpt, rest) := popPhase st.openPhases phase
    -- Only emit if this phase was open (prevents double-closing when recordPhase + error path overlap)
    if poppedOpt.isNone then return ()
    let st' := { st with openPhases := rest }
    set st'
    if st'.mode == .json then
      let mut extra : List (String × Lean.Json) := [
        ("ok", .bool ok),
        ("ms", .num durationMs)
      ]
      if !detail.isEmpty then extra := extra ++ [("detail", .str detail)]
      emitStderrJsonLocked st' (mkEventJson st' "phase_end" phase now extra)

/-- Close a phase on failure if it is still open, computing duration from its recorded start time. -/
def phaseFailIfOpen (phase : String) (detail : String := "") : IO Unit := do
  let now ← Ffi.nowMs
  sessionMutex.atomically do
    let st ← get
    if !st.active then return ()
    let (poppedOpt, rest) := popPhase st.openPhases phase
    match poppedOpt with
    | none => return ()
    | some p =>
      let ms := if now >= p.startMonoMs then (now - p.startMonoMs).toNat else 0
      let st' := { st with openPhases := rest }
      set st'
      if st'.mode == .json then
        let mut extra : List (String × Lean.Json) := [
          ("ok", .bool false),
          ("ms", .num ms)
        ]
        if !detail.isEmpty then extra := extra ++ [("detail", .str detail)]
        emitStderrJsonLocked st' (mkEventJson st' "phase_end" phase now extra)

/-- Emit a structured `diagnostic` NDJSON event on stderr (in json mode). -/
def emitDiagnostic (phase : String) (d : Diag) : IO Unit := do
  let now ← Ffi.nowMs
  sessionMutex.atomically do
    let st ← get
    if st.active && st.mode == .json then
      let extra : List (String × Lean.Json) := [
        ("severity", .str d.severity),
        ("file", .str d.file),
        ("line", .num d.line),
        ("col", .num d.col),
        ("code", .str d.code),
        ("message", .str d.message)
      ]
      emitStderrJsonLocked st (mkEventJson st "diagnostic" phase now extra)

private def emitHeartbeatTick : IO Unit := do
  let now ← Ffi.nowMs
  sessionMutex.atomically do
    let st ← get
    let some sub := st.activeSubprocesses.back? | return ()
    let phaseStartMs :=
      match st.openPhases.reverse.find? (fun p => p.name == sub.phase) with
      | some p => p.startMonoMs
      | none => sub.startMonoMs
    let phaseElapsedMs := if now >= phaseStartMs then (now - phaseStartMs).toNat else 0
    let subElapsedMs := if now >= sub.startMonoMs then (now - sub.startMonoMs).toNat else 0
    if !st.quiet then
      emitStdoutLocked st (formatHeartbeatLine sub.phase phaseElapsedMs sub.name sub.detail)
    if st.active && st.mode == .json then
      let mut extra : List (String × Lean.Json) := [
        ("subprocess", .str sub.name),
        ("status", .str "running"),
        ("phase_elapsed_ms", .num phaseElapsedMs),
        ("subprocess_elapsed_ms", .num subElapsedMs)
      ]
      if !sub.detail.isEmpty then extra := extra ++ [("detail", .str sub.detail)]
      emitStderrJsonLocked st (mkEventJson st "heartbeat" sub.phase now extra)

/-- Run a potentially long-running subprocess action with periodic heartbeats and
    `subprocess_start`/`subprocess_end` events.
    - Reuses an outer heartbeat ticker if already active (updating the reported subprocess
      label to the innermost active tool so nested steps never emit duplicate heartbeats).
    - Always terminates and joins its dedicated ticker task before returning or rethrowing. -/
def withSubprocessHeartbeat {α : Type}
    (phase subprocess : String) (detail : String := "")
    (exitCodeOf : α → Nat) (act : IO α) : IO α := do
  let subStart ← Ffi.nowMs
  let (shouldSpawnTicker, intervalMs) ← sessionMutex.atomically do
    let st ← get
    let effInterval := if st.active then st.heartbeatMs else defaultHeartbeatMs
    let spawn := effInterval > 0 && !st.tickerRunning
    let st' := {
      st with
      activeSubprocesses := st.activeSubprocesses.push {
        phase
        name := subprocess
        detail
        startMonoMs := subStart
      }
      tickerRunning := st.tickerRunning || spawn
    }
    set st'
    if st'.active && st'.mode == .json then
      let mut extra : List (String × Lean.Json) := [("subprocess", .str subprocess)]
      if !detail.isEmpty then extra := extra ++ [("detail", .str detail)]
      emitStderrJsonLocked st' (mkEventJson st' "subprocess_start" phase subStart extra)
    return (spawn, effInterval)

  let doneRef ← IO.mkRef false
  let tickerOpt : Option (Task (Except IO.Error Unit)) ←
    if shouldSpawnTicker then
      let t ← IO.asTask (prio := .dedicated) do
        let pollStepMs := Nat.min 100 intervalMs
        let mut nextTickMs := subStart + UInt64.ofNat intervalMs
        while !(← doneRef.get) do
          IO.sleep (UInt32.ofNat pollStepMs)
          if ← doneRef.get then break
          let now ← Ffi.nowMs
          if now >= nextTickMs then
            emitHeartbeatTick
            nextTickMs := now + UInt64.ofNat intervalMs
      pure (some t)
    else
      pure none

  let finish (exitCode : Nat) : IO Unit := do
    doneRef.set true
    if let some t := tickerOpt then
      let _ ← IO.wait t
    let tEnd ← Ffi.nowMs
    let ms := if tEnd >= subStart then (tEnd - subStart).toNat else 0
    sessionMutex.atomically do
      let st ← get
      let popped := if st.activeSubprocesses.isEmpty then #[] else st.activeSubprocesses.pop
      let st' := {
        st with
        activeSubprocesses := popped
        tickerRunning := if shouldSpawnTicker then false else st.tickerRunning
      }
      set st'
      if st'.active && st'.mode == .json then
        let mut extra : List (String × Lean.Json) := [
          ("subprocess", .str subprocess),
          ("ok", .bool (exitCode == 0)),
          ("exit_code", .num exitCode),
          ("ms", .num ms)
        ]
        if !detail.isEmpty then extra := extra ++ [("detail", .str detail)]
        emitStderrJsonLocked st' (mkEventJson st' "subprocess_end" phase tEnd extra)

  try
    let res ← act
    finish (exitCodeOf res)
    return res
  catch e =>
    finish 1
    throw e

/-- Run `IO.Process.output` with live periodic heartbeats and `subprocess_start`/`subprocess_end` events. -/
def runProcessWithHeartbeat (phase subprocess : String) (detail : String := "")
    (args : IO.Process.SpawnArgs) : IO IO.Process.Output :=
  withSubprocessHeartbeat phase subprocess detail (fun o => o.exitCode.toNat) (IO.Process.output args)

/-- Run a multi-step or batched subprocess action with live periodic heartbeats. -/
def withWorkHeartbeat {α : Type} (phase subprocess : String) (detail : String := "")
    (act : IO α) : IO α :=
  withSubprocessHeartbeat phase subprocess detail (fun _ => 0) act

/-- Close any remaining open phases with `ok=false` (guaranteeing balanced `phase_start`/`phase_end`)
    and emit the terminal `done` NDJSON event on stderr (in json mode). -/
def emitDone (ok : Bool)
    (outputPath : Option String := none)
    (reportPath : Option String := none)
    (failedPhase : Option String := none)
    (errorMsg : Option String := none) : IO Unit := do
  let now ← Ffi.nowMs
  sessionMutex.atomically do
    let st ← get
    if !st.active || st.doneEmitted then return ()
    -- Close any unclosed phases in LIFO order so NDJSON phase_start/phase_end are strictly balanced.
    if st.mode == .json then
      for p in st.openPhases.reverse do
        let ms := if now >= p.startMonoMs then (now - p.startMonoMs).toNat else 0
        emitStderrJsonLocked st (mkEventJson st "phase_end" p.name now [
          ("ok", .bool false),
          ("ms", .num ms)
        ])
    let st' := { st with openPhases := #[], doneEmitted := true }
    set st'
    if st'.mode == .json then
      let donePhase := failedPhase.getD "done"
      let mut extra : List (String × Lean.Json) := [
        ("ok", .bool ok),
        ("command", .str st'.command)
      ]
      if !st'.target.isEmpty then
        extra := extra ++ [("target", .str st'.target)]
      extra := extra ++ [
        ("output_path", match outputPath with | some p => .str p | none => .null),
        ("report_path", match reportPath with | some p => .str p | none => .null)
      ]
      if let some err := errorMsg then
        if !err.isEmpty then
          extra := extra ++ [("error", .str err)]
      emitStderrJsonLocked st' (mkEventJson st' "done" donePhase now extra)

end LakeportCli.Progress
