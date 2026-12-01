import LakeportCli.InitCParser
import LakeportCli.InitObjectAudit
import LakeportCli.Toolchain

namespace LakeportCli.InitArtifactBridge

open InitSemanticSpec

/-- Producer recipes observed against the pinned SDK. Other producers require their own bridge. -/
inductive Producer where
  | linuxAmd64
  | wasmO3
  deriving BEq, Repr

/-- Framework-owned toolchain configuration, never a descriptor's claimed compilation recipe.
The caller supplies a fresh disk work directory and a private Emscripten cache. -/
structure Authority where
  leanToolchain : System.FilePath
  emsdk : System.FilePath
  webRuntime : System.FilePath
  emCache : System.FilePath
  nativeCompiler : System.FilePath
  work : System.FilePath

/-- Physical association evidence only. Section inspection and symbol/descriptor bijection
remain required before constructing a planner's VerifiedMemberReceipt. -/
structure Association where
  parsed : ParsedCUnit
  recipe : ObservedCompileRecipe
  selectedTools : List (String × String)
  objectPath : System.FilePath
  deriving Repr

private def fail {α : Type} (why : String) : IO α := throw <| IO.userError why

private def exceptIO {α : Type} : Except String α → IO α
  | .ok x => pure x
  | .error e => fail e

/-- Parse the single fixed-target rule emitted by this bridge, including Make path escaping.
Unknown rules, comments, variables and malformed escapes refuse rather than lose dependencies. -/
def parseDependencies (text : String) : Except String (List String) := do
  let text := (text.replace "\\\r\n" " ").replace "\\\n" " "
  let targetPrefix := "lakeport-bridge.o:"
  unless text.startsWith targetPrefix do throw "unexpected dependency target"
  let chars := (text.drop targetPrefix.length).toString.toList
  let rec go : List Char → String → List String → Except String (List String)
    | [], cur, acc => .ok ((if cur.isEmpty then acc else cur :: acc).reverse)
    | '\\' :: c :: rest, cur, acc =>
      if c == ' ' || c == '\t' || c == '#' || c == '\\' || c == ':' then
        go rest (cur.push c) acc
      else .error "unsupported dependency escape"
    | '\\' :: [], _, _ => .error "truncated dependency escape"
    | '$' :: '$' :: rest, cur, acc => go rest (cur.push '$') acc
    | '$' :: _, _, _ => .error "dependency variable expansion"
    | '#' :: _, _, _ => .error "unexpected dependency comment"
    | c :: rest, cur, acc =>
      if c == ' ' || c == '\t' || c == '\n' || c == '\r' then
        go rest "" (if cur.isEmpty then acc else cur :: acc)
      else go rest (cur.push c) acc
  let paths ← go chars "" []
  unless !paths.isEmpty do throw "empty dependency list"
  return paths

private def pin (paths : Array System.FilePath) : IO (List (String × String)) := do
  let mut result : List (String × String) := []
  for path in paths do
    let real ← IO.FS.realPath path
    Toolchain.assertNotDevShm "association tool" real
    let row := (real.toString, ← Ffi.sha256File real.toString)
    unless result.contains row do result := result ++ [row]
  return result

private def cleanEnvironment (a : Authority) : Array (String × Option String) :=
  #[ ("PATH", some (a.leanToolchain.toString ++ "/bin:/usr/bin:/bin")),
     ("HOME", some (a.work / "home").toString),
     ("TMPDIR", some (a.work / "tmp").toString),
     ("TEMP", some (a.work / "tmp").toString),
     ("TMP", some (a.work / "tmp").toString),
     ("LC_ALL", some "C"), ("LANG", some "C"),
     ("EM_CACHE", some a.emCache.toString),
     ("EM_CONFIG", some (a.emsdk / ".emscripten").toString),
     ("EMCC_CORES", some "1"), ("LEAN_NUM_THREADS", some "1"),
     ("OMP_NUM_THREADS", some "1"), ("OPENBLAS_NUM_THREADS", some "1"),
     ("PYTHONNOUSERSITE", some "1"), ("PYTHONDONTWRITEBYTECODE", some "1"),
     ("CCACHE_DISABLE", some "1") ]

/-- Invocation paths are recorded separately. Their empty/private roles, selected
tool bytes and actual output bytes determine association identity. -/
private def environmentIdentity (a : Authority) (tools : List (String × String)) : String :=
  let slots := (cleanEnvironment a).map fun (k, v) =>
    if k == "HOME" then (k, some "$fresh-empty-home")
    else if ["TMPDIR", "TEMP", "TMP"].contains k then (k, some "$private-scratch")
    else if k == "EM_CACHE" then (k, some "$cache-with-literal-output-check")
    else (k, v)
  Ffi.sha256Str (reprStr ("lakeport-observed-producer-env/1", slots, tools))

private def run (a : Authority) (name : String) (cmd : System.FilePath)
    (args : Array String) : IO String := do
  let timeoutBin := System.FilePath.mk "/usr/bin/timeout"
  let perlBin := System.FilePath.mk "/usr/bin/perl"
  let result ←
    if ← timeoutBin.pathExists then
      IO.Process.output {
        cmd := timeoutBin.toString
        args := #["--kill-after=5", "180", cmd.toString] ++ args
        cwd := some a.work
        env := cleanEnvironment a
        inheritEnv := false
      }
    else if ← perlBin.pathExists then
      let perlScript :=
        "use POSIX qw(setsid); my $t = shift @ARGV; my $pid = fork(); die $! unless defined $pid; " ++
        "if ($pid == 0) { setsid(); exec @ARGV; exit 127; } " ++
        "$SIG{ALRM} = sub { kill -9, $pid; waitpid($pid, 0); exit 124; }; " ++
        "alarm($t); waitpid($pid, 0); my $st = $?; alarm(0); " ++
        "exit(($st == -1) ? 127 : (($st & 127) ? 128 + ($st & 127) : ($st >> 8)));"
      IO.Process.output {
        cmd := perlBin.toString
        args := #["-e", perlScript, "--", "180", cmd.toString] ++ args
        cwd := some a.work
        env := cleanEnvironment a
        inheritEnv := false
      }
    else
      IO.Process.output {
        cmd := cmd.toString
        args := args
        cwd := some a.work
        env := cleanEnvironment a
        inheritEnv := false
      }
  IO.FS.writeFile (a.work / (name ++ ".stdout")) result.stdout
  IO.FS.writeFile (a.work / (name ++ ".stderr")) result.stderr
  let argv := Lean.Json.arr ((#[cmd.toString] ++ args).map Lean.Json.str)
  IO.FS.writeFile (a.work / (name ++ ".command.json")) argv.compress
  unless result.exitCode == 0 do fail s!"association command failed: {name} ({result.exitCode})"
  return result.stdout

private def headerPins (dep source : System.FilePath) : IO (List (String × String)) := do
  let names ← exceptIO <| parseDependencies (← IO.FS.readFile dep)
  let source ← IO.FS.realPath source
  let mut paths : Array System.FilePath := #[]
  for name in names do
    let path := System.FilePath.mk name
    unless path.isAbsolute do fail "nonabsolute dependency path"
    let path ← IO.FS.realPath path
    Toolchain.assertNotDevShm "association dependency" path
    if path != source then paths := paths.push path
  let rows ← pin paths
  unless !rows.isEmpty do fail "no transitive headers observed"
  return rows

private def objectTarget (producer : Producer) (bytes : ByteArray) : Bool :=
  match producer with
  | .wasmO3 => bytes.size >= 8 &&
      (bytes.extract 0 8).data.toList == [0, 97, 115, 109, 1, 0, 0, 0]
  | .linuxAmd64 => bytes.size >= 20 &&
      (bytes.extract 0 7).data.toList == [127, 69, 76, 70, 2, 1, 1] &&
      bytes[16]! == 1 && bytes[17]! == 0 && bytes[18]! == 62 && bytes[19]! == 0

/-- Recompile exact parsed C under a framework-selected recipe, and compare literal bytes
with the archive member supplied by the caller. No external receipt can skip compilation.
The caller must bound this whole operation's memory/disk/time; this function acquires the
canonical nonblocking compiler locks itself. Its output is not yet optimizer admission. -/
def observe (a : Authority) (producer : Producer) (unitName : String)
    (cBytes memberBytes : ByteArray) : IO Association := do
  for path in #[a.work, a.emCache, a.leanToolchain, a.emsdk, a.webRuntime, a.nativeCompiler] do
    unless path.isAbsolute do fail "association authority paths must be absolute"
    Toolchain.assertNotDevShm "association path" path
  unless !unitName.isEmpty && unitName.toList.all (fun c =>
      c.isAlphanum || c == '_' || c == '.') && unitName != "." && unitName != ".." do
    fail "invalid association unit name"
  let some cText := String.fromUTF8? cBytes | fail "non-UTF8 generated C"
  let parsed := InitCParser.parseGeneratedCUnit Ffi.sha256Str cText unitName
  if parsed.hasForbiddenCtorOrAsm then fail s!"forbidden generated C: {parsed.forbiddenReason}"
  unless objectTarget producer memberBytes do fail "archive member target mismatch"
  if ← a.work.pathExists then fail "association requires a fresh work directory"
  Toolchain.withCompileLocks do
    if ← a.work.pathExists then fail "association work directory appeared before acquisition"
    IO.FS.createDirAll (a.work / "home")
    IO.FS.createDirAll (a.work / "tmp")
    let compiler ← IO.FS.realPath (match producer with
      | .linuxAmd64 => a.nativeCompiler
      | .wasmO3 => a.emsdk / "upstream/emscripten" / Toolchain.batName "emcc")
    let header := match producer with
      | .linuxAmd64 => a.leanToolchain / "include/lean/lean.h"
      | .wasmO3 => a.webRuntime / "build/include/lean/lean.h"
    let flags := match producer with
      | .linuxAmd64 => #["-O2", "-fPIC", "-I" ++ (a.leanToolchain / "include").toString, "-x", "c"]
      | .wasmO3 => #["-O3", "-DNDEBUG", "-ffp-contract=off", "-fdata-sections",
          "-ffunction-sections", "-fvisibility=hidden", "-fwasm-exceptions", "-w",
          "-I" ++ (a.webRuntime / "build/include").toString, "-DLEAN_EMSCRIPTEN", "-x", "c"]
    let timeoutWrapper :=
      if ← (System.FilePath.mk "/usr/bin/timeout").pathExists then System.FilePath.mk "/usr/bin/timeout"
      else System.FilePath.mk "/usr/bin/perl"
    let mut tools := #[compiler, header, timeoutWrapper]
    match producer with
    | .linuxAmd64 =>
      let triple ← run a "target" compiler #["-dumpmachine"]
      unless triple.trimAscii.toString == "x86_64-linux-gnu" do fail "unadmitted native compiler target"
      for backend in #["cc1", "as"] do
        let path ← run a ("resolve-" ++ backend) compiler #["-print-prog-name=" ++ backend]
        let name := path.trimAscii.toString
        let mut path := System.FilePath.mk name
        unless path.isAbsolute do
          unless !name.isEmpty && !name.contains '/' do fail "invalid native backend path"
          let mut found := false
          for dir in #[a.leanToolchain / "bin", System.FilePath.mk "/usr/bin", System.FilePath.mk "/bin"] do
            if !found && (← (dir / name).pathExists) then
              path := dir / name
              found := true
          unless found do fail "native backend not found in clean PATH"
        tools := tools.push path
    | .wasmO3 =>
      tools := tools ++ #[a.emsdk / "upstream/emscripten/emcc.py",
        a.emsdk / "upstream/bin" / Toolchain.exeName "clang", a.emsdk / ".emscripten"]
    let before ← pin tools
    let source := a.work / (unitName ++ ".c")
    let output := a.work / (unitName ++ ".o")
    IO.FS.writeBinFile source cBytes
    let _ ← run a "dependencies" compiler
      (flags ++ #["-M", "-MT", "lakeport-bridge.o", "-MF", (a.work / "before.d").toString, source.toString])
    let deps ← headerPins (a.work / "before.d") source
    let headerReal ← IO.FS.realPath header
    let headerHash ← Ffi.sha256File headerReal.toString
    unless deps.contains (headerReal.toString, headerHash) do fail "pinned Lean header missing from dependencies"
    let _ ← run a "compile" compiler
      (flags ++ #["-c", source.toString, "-o", output.toString,
        "-MD", "-MT", "lakeport-bridge.o", "-MF", (a.work / "after.d").toString])
    unless deps == (← headerPins (a.work / "after.d") source) do fail "dependencies changed during compilation"
    unless before == (← pin tools) do fail "selected tool or header changed during compilation"
    unless cBytes == (← IO.FS.readBinFile source) do fail "generated C changed during compilation"
    let observed ← IO.FS.readBinFile output
    unless objectTarget producer observed do fail "compiler output target mismatch"
    unless observed == memberBytes do fail "C-to-archive-object byte mismatch"
    let recipe : ObservedCompileRecipe := {
      compilerRealPath := compiler.toString
      compilerSha256 := ← Ffi.sha256File compiler.toString
      cflags := flags.toList
      depHeaders := deps
      pinnedLeanHeaderPath := headerReal.toString
      pinnedLeanHeaderSha256 := headerHash
      allowedHeaderPrefixes := []
      cleanEnvKeyDigest := environmentIdentity a before
      cSha256 := Ffi.sha256Bytes cBytes
      objSha256 := Ffi.sha256Bytes observed
      parserVersion := currentParserVersion
    }
    let _ ← exceptIO <| deriveCModeVerified recipe
    let pairsJson (xs : List (String × String)) : Lean.Json :=
      .arr (xs.toArray.map fun (path, hash) => .arr #[.str path, .str hash])
    let record := Lean.Json.mkObj [
      ("schema", .str "lakeport-observed-c-object-association/1"),
      ("scope", .str "physical_association_not_planner_admission"),
      ("compiler_path", .str recipe.compilerRealPath),
      ("compiler_sha256", .str recipe.compilerSha256),
      ("flags", .arr (flags.map .str)),
      ("c_sha256", .str recipe.cSha256), ("object_sha256", .str recipe.objSha256),
      ("pinned_lean_header", .str recipe.pinnedLeanHeaderPath),
      ("pinned_lean_header_sha256", .str recipe.pinnedLeanHeaderSha256),
      ("dependencies", pairsJson deps), ("selected_tools", pairsJson before),
      ("clean_environment_sha256", .str recipe.cleanEnvKeyDigest),
      ("actual_environment", .arr ((cleanEnvironment a).map fun (k, v) =>
        .arr #[.str k, v.map Lean.Json.str |>.getD .null])),
      ("parser_version", .str parsed.parserVersion),
      ("before_depfile_sha256", .str (← Ffi.sha256File (a.work / "before.d").toString)),
      ("after_depfile_sha256", .str (← Ffi.sha256File (a.work / "after.d").toString))
    ]
    IO.FS.writeFile (a.work / "observation.json") record.compress
    return { parsed, recipe, selectedTools := before, objectPath := output }

/-- Join physical association and actual metadata inspection. The external inspector
is executed and pinned; the Lean byte inspector additionally checks nested Wasm
metadata and ELF initialization types. Symbol/descriptor cross-checking remains
the planner's responsibility. No externally reported recipe is consumed. -/
def observeForPlanner (a : Authority) (producer : Producer) (unitName : String)
    (cBytes memberBytes : ByteArray) : IO (Association × VerifiedMemberReceipt) := do
  let observed ← observe a producer unitName cBytes memberBytes
  let sections ← exceptIO <| match producer with
    | .linuxAmd64 => InitObjectAudit.inspectElf memberBytes
    | .wasmO3 => InitObjectAudit.inspectWasm memberBytes
  let tool ← IO.FS.realPath (match producer with
    | .linuxAmd64 => System.FilePath.mk "/usr/bin/readelf"
    | .wasmO3 => a.emsdk / "upstream/bin" / Toolchain.exeName "llvm-readobj")
  let before ← pin #[tool]
  let output ← run a "object-metadata" tool (match producer with
    | .linuxAmd64 => #["-SW", observed.objectPath.toString]
    | .wasmO3 => #["--all", observed.objectPath.toString])
  unless !output.trimAscii.toString.isEmpty do fail "empty external object inspection"
  unless before == (← pin #[tool]) do fail "object inspector changed during invocation"
  unless memberBytes == (← IO.FS.readBinFile observed.objectPath) do fail "object changed during metadata inspection"
  let audit : ObservedSectionAudit := {
    objFormat := match producer with | .linuxAmd64 => "elf64-rel" | .wasmO3 => "wasm32-obj"
    sections
    auditToolPath := tool.toString
    auditToolSha256 := ← Ffi.sha256File tool.toString
    objSha256 := Ffi.sha256Bytes memberBytes
  }
  let receipt ← exceptIO <| buildVerifiedMemberReceipt Ffi.sha256Str observed.recipe audit
  let record := Lean.Json.mkObj [
    ("schema", .str "lakeport-observed-member-admission/1"),
    ("object_sha256", .str receipt.objSha256),
    ("recipe_sha256", .str receipt.compileRecipeSha256),
    ("section_audit_sha256", .str receipt.sectionAuditSha256),
    ("audit_tool_path", .str audit.auditToolPath),
    ("audit_tool_sha256", .str audit.auditToolSha256),
    ("external_report_sha256", .str (Ffi.sha256Str output)),
    ("sections", .arr (sections.toArray.map .str))
  ]
  IO.FS.writeFile (a.work / "member-admission.json") record.compress
  return (observed, receipt)

end LakeportCli.InitArtifactBridge
