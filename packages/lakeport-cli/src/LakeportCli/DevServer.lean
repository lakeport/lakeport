import Std.Data.HashMap
import Std.Net.Addr
import Std.Internal.UV.TCP
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Config
import LakeportCli.PluginHooks
import LakeportCli.Pipeline
import LakeportCli.Build
import LakeportCli.NativeDev
import LakeportCli.NativeAndroidDev
import LakeportCli.Mcp.DevEndpoint

namespace LakeportCli.DevServer

private structure FileStamp where
  mtimeNs : UInt64
  sha256 : String
  deriving BEq, Inhabited

private def isWatchedExt (name : String) : Bool :=
  name.endsWith ".css" || name.endsWith ".lp" || name.endsWith ".lean" ||
  name.endsWith ".svg" || name.endsWith ".json" || name.endsWith ".toml" ||
  name == "lakefile.toml" || name == "lakeport.json"

private partial def walkAllRegularFiles (d : System.FilePath) (acc : Array System.FilePath) :
    IO (Array System.FilePath) := do
  if !(← d.pathExists) || !(← d.isDir) then return acc
  let mut cur := acc
  for e in (← d.readDir) do
    let fn := e.fileName
    if fn == ".lakeport" || fn == "dist" || fn == ".git" || fn == ".lake" || fn == "node_modules" then
      continue
    if ← e.path.isDir then
      cur ← walkAllRegularFiles e.path cur
    else
      cur := cur.push e.path
  return cur

private partial def collectWatchedFiles (packages : Array Package)
    (cfgOpt : Option Config.ResolvedConfig := none) : IO (Array System.FilePath) := do
  let mut out : Array System.FilePath := #[]
  let rec walkDir (d : System.FilePath) (acc : Array System.FilePath) : IO (Array System.FilePath) := do
    if !(← d.pathExists) then return acc
    let mut cur := acc
    for e in (← d.readDir) do
      let fn := e.fileName
      if fn == ".lakeport" || fn == "dist" || fn == ".git" || fn == ".lake" || fn == "node_modules" then
        continue
      if ← e.path.isDir then
        cur ← walkDir e.path cur
      else if isWatchedExt fn then
        cur := cur.push e.path
    return cur

  for pkg in packages do
    if pkg.isSdk then
      continue
    for topFile in #["lakefile.toml", "lakeport.json", ".env", ".env.local", ".env.development", ".env.development.local"] do
      let fp := pkg.root / topFile
      if ← fp.pathExists then
        out := out.push fp
    if let some cssRel := pkg.lakeport.css then
      if !cssRel.isEmpty then
        let cp := pkg.root / cssRel
        if ← cp.pathExists then
          out := out.push cp
    if let some pl := pkg.lakeport.plugin then
      if let some wm := pl.webModule then
        let wp := pkg.root / wm
        if ← wp.pathExists then
          out := out.push wp
    out ← walkDir pkg.srcDir out

  if let some cfg := cfgOpt then
    if let some entry := cfg.css.entry then
      let p := cfg.root / entry
      if ← p.pathExists then out := out.push p
    if let some twIn := cfg.css.tailwind.input then
      let p := cfg.root / twIn
      if ← p.pathExists then out := out.push p
    for envFile in cfg.env.loadedFiles do
      let p := cfg.root / envFile
      if ← p.pathExists then out := out.push p
    out ← walkAllRegularFiles (cfg.root / cfg.assets.assetsDir) out
    out ← walkAllRegularFiles (cfg.root / cfg.assets.publicDir) out
    if let some fdir := cfg.assets.fontsDir then
      out ← walkAllRegularFiles (cfg.root / fdir) out

  let sorted := out.qsort (fun a b => Toolchain.byteLt a.toString b.toString)
  let mut dedup : Array System.FilePath := #[]
  for p in sorted do
    if dedup.isEmpty || dedup.back!.toString != p.toString then
      dedup := dedup.push p
  pure dedup

private def snapshotFiles (files : Array System.FilePath) (prev : Std.HashMap String FileStamp) :
    IO (Std.HashMap String FileStamp × Array String) := do
  let mut next : Std.HashMap String FileStamp := {}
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

  pure (next, changed)

/-! ## Lean-native static HTTP/1.1 server (`lakeport serve <dir>`)

Pure Lean over `Std.Internal.UV.TCP` (no C changes): percent-decoded, traversal-checked paths,
SSG route directories (`/motion` → `motion/index.html`) before the SPA fallback, and `gzip`
negotiation for precompressed `<file>.gz` siblings (`Content-Encoding: gzip`,
`Vary: Accept-Encoding`, ORIGINAL Content-Type, `.gz` used only if its mtime ≥ the file's). -/

/-- MIME table (mirrors the C server's `mime_for_path`). -/
def mimeForPath (p : String) : String :=
  let ext := match (p.splitOn "/").getLast? with
    | some base => match (base.splitOn ".").getLast? with
      | some e => if (base.splitOn ".").length > 1 then "." ++ e else ""
      | none => ""
    | none => ""
  match ext with
  | ".html" | ".htm" => "text/html; charset=utf-8"
  | ".mjs" | ".js" => "text/javascript; charset=utf-8"
  | ".wasm" => "application/wasm"
  | ".css" => "text/css; charset=utf-8"
  | ".lpcss" => "application/octet-stream"
  | ".ttf" => "font/ttf"
  | ".otf" => "font/otf"
  | ".woff" => "font/woff"
  | ".woff2" => "font/woff2"
  | ".apk" => "application/vnd.android.package-archive"
  | ".json" | ".map" => "application/json; charset=utf-8"
  | ".toml" => "application/toml; charset=utf-8"
  | ".xml" => "application/xml; charset=utf-8"
  | ".png" => "image/png"
  | ".jpg" | ".jpeg" => "image/jpeg"
  | ".webp" => "image/webp"
  | ".gif" => "image/gif"
  | ".avif" => "image/avif"
  | ".svg" => "image/svg+xml"
  | ".ico" => "image/x-icon"
  | ".txt" => "text/plain; charset=utf-8"
  | ".gz" => "application/gzip"
  | _ => "application/octet-stream"

private def hexVal? (c : Char) : Option Nat :=
  if '0' ≤ c && c ≤ '9' then some (c.toNat - '0'.toNat)
  else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 'a'.toNat + 10)
  else if 'A' ≤ c && c ≤ 'F' then some (c.toNat - 'A'.toNat + 10)
  else none

/-- Strip `?query`/`#fragment`, percent-decode (UTF-8), and reject anything that is not an absolute
    path or that contains `..`, NUL, `\` or an empty segment pattern `//`. -/
def sanitizeUrlPath (raw : String) : Option String := Id.run do
  let cut := strTakeWhile raw (fun c => c != '?' && c != '#')
  let cs := cut.toList.toArray
  let mut bytes : ByteArray := .empty
  let mut i := 0
  while i < cs.size do
    let c := cs[i]!
    if c == '%' && i + 2 < cs.size then
      match hexVal? cs[i+1]!, hexVal? cs[i+2]! with
      | some hi, some lo =>
        let b := hi * 16 + lo
        if b == 0 then return none
        bytes := bytes.push b.toUInt8
        i := i + 3
        continue
      | _, _ => pure ()
    bytes := bytes ++ c.toString.toUTF8
    i := i + 1
  let some out := String.fromUTF8? bytes | return none
  if !out.startsWith "/" then return none
  if (out.splitOn "..").length > 1 then return none
  if (out.splitOn "\\").length > 1 then return none
  if (out.splitOn "//").length > 1 then return none
  return some out

private def isRegularFile (p : System.FilePath) : IO Bool := do
  try
    let md ← p.metadata
    pure (md.type == .file)
  catch _ => pure false

private def isDirectory (p : System.FilePath) : IO Bool := do
  try
    let md ← p.metadata
    pure (md.type == .dir)
  catch _ => pure false

/-- Resolve a sanitized path under `root`: exact file; directory → `index.html`; extension-less
    route → `<route>/index.html` (SSG output) if it exists; otherwise the SPA `index.html`.
    The final real path must stay inside the real `root` (symlink traversal guard). -/
def resolveStaticPath (root : System.FilePath) (clean : String) : IO (Option System.FilePath) := do
  let rel := strDropWhile clean (· == '/')
  let trimmed := strDropRightWhile rel (· == '/')
  let base := (trimmed.splitOn "/").getLast?.getD ""
  let mut cand : Option System.FilePath := none
  if trimmed.isEmpty then
    cand := some (root / "index.html")
  else
    let p := root / trimmed
    if ← isRegularFile p then
      cand := some p
    else if ← isRegularFile (p / "index.html") then
      cand := some (p / "index.html")
    else if !trimmed.startsWith "__lakeport_" && (base.splitOn ".").length == 1 then
      cand := some (root / "index.html")
  let some c := cand | return none
  if !(← isRegularFile c) then return none
  let realRoot ← IO.FS.realPath root
  let realC ← IO.FS.realPath c
  let pfx := if realRoot.toString.endsWith "/" then realRoot.toString else realRoot.toString ++ "/"
  if !realC.toString.startsWith pfx then return none
  return some c

/-- `true` when `Accept-Encoding` lists `enc` (or `*` when `allowWildcard`) without `q=0`. -/
def acceptsEncoding (headerVal enc : String) (allowWildcard : Bool := true) : Bool :=
  (headerVal.splitOn ",").any fun part =>
    let fields := (part.splitOn ";").map strTrim
    let tok := (fields.head?.getD "").toLower
    let qZero := fields.drop 1 |>.any fun f =>
      let f' := (f.replace " " "").toLower
      f' == "q=0" || f' == "q=0.0" || f' == "q=0.00" || f' == "q=0.000"
    (tok == enc || (allowWildcard && tok == "*")) && !qZero

/-- `true` when `Accept-Encoding` lists `gzip` (or `*`) without `q=0`. -/
def acceptsGzip (headerVal : String) : Bool :=
  acceptsEncoding headerVal "gzip" true

/-- `true` when `Accept-Encoding` explicitly lists `br` without `q=0`. -/
def acceptsBrotli (headerVal : String) : Bool :=
  acceptsEncoding headerVal "br" false

private def headerValue (headerLines : List String) (name : String) : Option String :=
  headerLines.findSome? fun l =>
    match l.splitOn ":" with
    | k :: vs => if (strTrim k).toLower == name.toLower then some (strTrim (":".intercalate vs)) else none
    | [] => none

/-- Decide the response for one request: `(status, reason, headers, body, isHead)`. -/
def staticResponse (root : System.FilePath) (method target : String) (headerLines : List String) :
    IO (Nat × String × Array (String × String) × ByteArray) := do
  let txt (code : Nat) (reason : String) : IO (Nat × String × Array (String × String) × ByteArray) :=
    pure (code, reason, #[("Content-Type", "text/plain; charset=utf-8")], (reason ++ "\n").toUTF8)
  if method == "OPTIONS" then
    return (204, "No Content", #[("Access-Control-Allow-Methods", "GET, HEAD, OPTIONS"),
      ("Access-Control-Allow-Headers", "*")], .empty)
  if method != "GET" && method != "HEAD" then
    return ← txt 405 "Method Not Allowed"
  let some clean := sanitizeUrlPath target | return ← txt 403 "Forbidden"
  let some file ← resolveStaticPath root clean | return ← txt 404 "Not Found"
  let mime := mimeForPath file.toString
  let br : System.FilePath := file.toString ++ ".br"
  let gz : System.FilePath := file.toString ++ ".gz"
  let hasBr ← isRegularFile br
  let hasGz ← isRegularFile gz
  let ae := headerValue headerLines "accept-encoding"
  let wantBr := ae.map acceptsBrotli |>.getD false
  let wantGz := ae.map acceptsGzip |>.getD false
  let mtFile ← Ffi.fileMtimeNs file.toString
  let mtBr ← if hasBr then Ffi.fileMtimeNs br.toString else pure 0
  let mtGz ← if hasGz then Ffi.fileMtimeNs gz.toString else pure 0
  let freshBr := hasBr && mtBr != 0 && mtBr ≥ mtFile
  let freshGz := hasGz && mtGz != 0 && mtGz ≥ mtFile
  let vary : Array (String × String) := if freshBr || freshGz then #[("Vary", "Accept-Encoding")] else #[]
  if wantBr && freshBr then
    let body ← IO.FS.readBinFile br
    return (200, "OK", #[("Content-Type", mime), ("Content-Encoding", "br")] ++ vary, body)
  if wantGz && freshGz then
    let body ← IO.FS.readBinFile gz
    return (200, "OK", #[("Content-Type", mime), ("Content-Encoding", "gzip")] ++ vary, body)
  let body ← IO.FS.readBinFile file
  return (200, "OK", #[("Content-Type", mime)] ++ vary, body)

private def awaitUv {α : Type} [Nonempty α] (p : IO.Promise (Except IO.Error α)) : IO α := do
  match ← IO.wait p.result! with
  | .ok v => pure v
  | .error e => throw e

private def findHeaderEnd (b : ByteArray) : Option Nat := Id.run do
  if b.size < 4 then return none
  for i in [0:b.size - 3] do
    if b.get! i == 13 && b.get! (i+1) == 10 && b.get! (i+2) == 13 && b.get! (i+3) == 10 then
      return some i
  return none

private def handleStaticClient (root : System.FilePath) (c : Std.Internal.UV.TCP.Socket) : IO Unit := do
  let mut buf : ByteArray := .empty
  let mut hdrEnd : Option Nat := none
  while hdrEnd.isNone && buf.size < 65536 do
    match ← awaitUv (← c.recv? 16384) with
    | none => break
    | some chunk =>
      buf := buf ++ chunk
      hdrEnd := findHeaderEnd buf
  let some he := hdrEnd | return ()
  let head := (String.fromUTF8? (buf.extract 0 he)).getD ""
  let lines := (head.splitOn "\r\n")
  let reqLine := lines.head?.getD ""
  let (method, target) := match (reqLine.splitOn " ").filter (!·.isEmpty) with
    | m :: t :: _ => (m, t)
    | _ => ("", "")
  let (code, reason, hdrs, body) ←
    if method.isEmpty then
      pure (400, "Bad Request", #[("Content-Type", "text/plain; charset=utf-8")], "Bad Request\n".toUTF8)
    else
      try staticResponse root method target (lines.drop 1)
      catch _ => pure (500, "Internal Server Error", #[("Content-Type", "text/plain; charset=utf-8")], "Read Error\n".toUTF8)
  let mut hdrText := s!"HTTP/1.1 {code} {reason}\r\n"
  for (k, v) in hdrs do
    hdrText := hdrText ++ s!"{k}: {v}\r\n"
  hdrText := hdrText ++ s!"Content-Length: {body.size}\r\nCache-Control: no-store\r\n" ++
    "Access-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n"
  let payload := if method == "HEAD" then #[hdrText.toUTF8] else #[hdrText.toUTF8, body]
  awaitUv (← c.send payload)
  try awaitUv (← c.shutdown) catch _ => pure ()

/-- Serve a static web directory over HTTP/1.1 (`lakeport serve <dir>`): SSG route directories,
    SPA fallback, traversal protection and precompressed-gzip negotiation (Lean-native). -/
def serveStatic (dir : System.FilePath) (host : String := "0.0.0.0") (port : UInt32 := 8787)
    (readyPortFile : String := "") : IO Unit := do
  if port.toNat > 65535 then throw <| IO.userError "serve: port must be in 0..65535"
  if !(← dir.pathExists) || !(← dir.isDir) then
    throw <| IO.userError s!"directory not found: {dir}"
  let hostStr := if host.isEmpty then "0.0.0.0" else host
  let some ip := Std.Net.IPv4Addr.ofString hostStr
    | throw <| IO.userError s!"serve: invalid IPv4 address {hostStr}"
  let srv ← Std.Internal.UV.TCP.Socket.new
  srv.bind (.v4 { addr := ip, port := port.toUInt16 })
  srv.listen 128
  let actualPort : Nat ← match ← srv.getSockName with
    | .v4 a => pure a.port.toNat
    | .v6 a => pure a.port.toNat
  if !readyPortFile.isEmpty then
    IO.FS.writeFile readyPortFile s!"{actualPort}\n"
  IO.println s!"lakeport serve: http://{hostStr}:{actualPort}/ -> {dir} (gzip negotiation, SSG routes, SPA fallback)"
  (← IO.getStdout).flush
  while true do
    let c ← awaitUv (← srv.accept)
    let _ ← IO.asTask (prio := .dedicated) do
      try handleStaticClient dir c
      catch e => IO.eprintln s!"lakeport serve: client error: {e}"

/-- Build a checked candidate for the selected native host. Apple packaging stays
    deferred; source preparation does not contact a linked Mac. -/
private def buildDev (projectDir : System.FilePath) (platform : String)
    (dist : Option System.FilePath := none) (quiet : Bool := false)
    (androidKey : Option System.FilePath := none) : IO (Except CliError Build.BuildResult) :=
  match platform with
  | "web" => Build.buildWeb projectDir dist quiet (modeOverride := some "spa") (command := "serve")
  | "linux" => Build.buildLinux projectDir quiet (devModule := true) (distOverride := dist)
  | "windows" => Build.buildWindows projectDir quiet (devModule := true) (distOverride := dist)
  | "android" => Build.buildAndroid projectDir quiet (devModule := true) (distOverride := dist) (devPublicKey := androidKey)
  | "macos" | "ios" => Build.prepareNative projectDir platform quiet (command := "serve")
  | _ => pure (.error (.projectError s!"invalid dev platform: {platform}"))

private def parseRawHttpHeaders (raw : String) : Array (String × String) := Id.run do
  let mut out : Array (String × String) := #[]
  for line in raw.splitOn "\n" do
    let clean := line.replace "\r" ""
    if clean.isEmpty then continue
    match clean.splitOn ":" with
    | k :: vs =>
      let key := strTrim k
      if !key.isEmpty then
        out := out.push (key, strTrim (":".intercalate vs))
    | [] => pure ()
  return out

private def formatMiddlewareWireReply (resp : PluginHooks.ServerMiddlewareResp) : String :=
  let code := if resp.status < 100 || resp.status > 599 then 500 else resp.status
  let statusStr := s!"{code / 100}{(code / 10) % 10}{code % 10}"
  let ct := (resp.contentType.replace "\r" "").replace "\n" ""
  let ctEff := if ct.isEmpty then "text/plain; charset=utf-8" else ct
  s!"{statusStr}\n{ctEff}\n{resp.body}"

/-- Resolve dev file-watcher polling interval from `LAKEPORT_DEV_POLL_MS`
    (default 250ms, bounded to 25..5000ms). -/
def resolveDevPollMs : IO UInt32 := do
  let raw := ((← IO.getEnv "LAKEPORT_DEV_POLL_MS").map strTrim).getD ""
  if raw.isEmpty then
    return 250
  match raw.toNat? with
  | some n =>
    let bounded := max 25 (min 5000 n)
    return bounded.toUInt32
  | none => return 250

private structure BenchTelemetry where
  epoch : Nat := 0
  pollIntervalMs : Nat := 250
  failedRebuilds : Nat := 0
  hasRebuild : Bool := false
  kind : String := "idle"
  ok : Bool := true
  detectMs : Nat := 0
  transpileMs : Nat := 0
  leanMs : Nat := 0
  codegenMs : Nat := 0
  wasmMs : Nat := 0
  publishMs : Nat := 0
  totalMs : Nat := 0
  analyzeMs : Nat := 0
  checkMs : Nat := 0
  compileMs : Nat := 0
  linkMs : Nat := 0
  deriving Repr, Inhabited

private def BenchTelemetry.toJson (bt : BenchTelemetry) : Lean.Json :=
  let lastRebuildJson : Lean.Json :=
    if !bt.hasRebuild then .null
    else Lean.Json.mkObj [
      ("epoch", .num bt.epoch),
      ("kind", .str bt.kind),
      ("ok", .bool bt.ok),
      ("detectMs", .num bt.detectMs),
      ("transpileMs", .num bt.transpileMs),
      ("leanMs", .num bt.leanMs),
      ("codegenMs", .num bt.codegenMs),
      ("wasmMs", .num bt.wasmMs),
      ("publishMs", .num bt.publishMs),
      ("totalMs", .num bt.totalMs),
      ("phases", Lean.Json.mkObj [
        ("analyze", .num bt.analyzeMs),
        ("check", .num bt.checkMs),
        ("compile", .num bt.compileMs),
        ("link", .num bt.linkMs)
      ])
    ]
  Lean.Json.mkObj [
    ("schema", .str "lakeport-bench-telemetry/1"),
    ("epoch", .num bt.epoch),
    ("pollIntervalMs", .num bt.pollIntervalMs),
    ("failedRebuilds", .num bt.failedRebuilds),
    ("detectMs", .num bt.detectMs),
    ("transpileMs", .num bt.transpileMs),
    ("leanMs", .num bt.leanMs),
    ("codegenMs", .num bt.codegenMs),
    ("wasmMs", .num bt.wasmMs),
    ("publishMs", .num bt.publishMs),
    ("totalMs", .num bt.totalMs),
    ("lastRebuild", lastRebuildJson)
  ]

private def phaseTimingMs (timings : Array Pipeline.PhaseTiming) (phaseName : String) : Nat :=
  timings.foldl (fun acc t => if t.phase == phaseName then acc + t.durationMs else acc) 0

private def jsonSecondsToMs (j : Lean.Json) : Nat :=
  let s := strTrim j.compress
  match s.splitOn "." with
  | [whole] => (whole.toNat?.getD 0) * 1000
  | whole :: frac :: _ =>
    let w := whole.toNat?.getD 0
    let f3 := strTake (frac ++ "000") 3
    w * 1000 + f3.toNat?.getD 0
  | _ => 0

private def extractObjectCompileMs (reportJson : Lean.Json) : Nat :=
  match reportJson.getObjVal? "phases" with
  | .ok phasesObj =>
    match phasesObj.getObjVal? "object_cache" with
    | .ok ocObj =>
      match ocObj.getObjVal? "compile_seconds" with
      | .ok secs => jsonSecondsToMs secs
      | .error _ => 0
    | .error _ => 0
  | .error _ => 0

/-- Build `projectDir` for the selected platform and run the Persistent-Session HMR + Tier-1 MCP server (`lakeport dev <project>`). -/
def runDevServer (projectDir : System.FilePath) (host : String := "0.0.0.0") (port : UInt32 := 8787)
    (readyPortFile : String := "") (stopFlagFile : Option System.FilePath := none)
    (enableMcp : Bool := true) (platform : String := "web") : IO Unit := do
  if port.toNat > 65535 then throw <| IO.userError "dev: port must be in 0..65535"
  let devPollMs ← resolveDevPollMs
  let envDisable := ((← IO.getEnv "LAKEPORT_DISABLE_MCP").map (fun s => (strTrim s).toLower)).getD ""
  let mcpDisabledByEnv := envDisable == "1" || envDisable == "true" || envDisable == "yes"
  let mcpActive := enableMcp && !mcpDisabledByEnv

  let native0 ← if platform == "linux" || platform == "windows" then some <$> NativeDev.create platform else pure none
  let android0 ← if platform == "android" then some <$> NativeAndroidDev.create else pure none
  let privateDist := (native0.map (·.root / "build")).orElse (fun _ => android0.map (·.root / "build"))
  let androidKey := android0.map NativeAndroidDev.publicKey
  IO.println s!"lakeport dev: initial {platform} build for {projectDir}…"
  let initRes ← match ← buildDev projectDir platform privateDist (androidKey := androidKey) with
    | .ok r => pure r
    | .error (.buildFailed diags phase) =>
      for d in diags do
        IO.eprintln d.format
      throw <| IO.userError s!"initial dev build failed in {phase}"
    | .error e =>
      throw <| IO.userError e.toString

  if platform != "web" && platform != "linux" && platform != "windows" && platform != "android" then
    IO.println "lakeport dev: native checked builds + CSS; compiled behavior admission requires a host loader (not rebuild/relaunch HMR)"
  let nativeInitial ← match native0 with
    | some session => some <$> NativeDev.publish session initRes 1
    | none => pure none
  let nativeRef ← IO.mkRef nativeInitial
  let androidInitial ← match android0 with
    | some session => some <$> NativeAndroidDev.publish session initRes 1
    | none => pure none
  let androidRef ← IO.mkRef androidInitial
  let publicationRef ← IO.mkRef (1 : Nat)
  let nativeExitRef ← IO.mkRef (none : Option UInt32)
  let distDir := initRes.distDir

  -- Initialize Vite-style dev pipeline & run `configureServer` hooks (proxy rules, middlewares, HMR hooks)
  let devCfg ← match initRes.config with
    | some c => pure { c with command := "serve" }
    | none =>
      match ← Config.loadResolvedConfig initRes.app "serve" platform false with
      | .ok c => pure c
      | .error e => throw <| IO.userError e.toString
  let devPipeline ← match ← Pipeline.PipelineInstance.create devCfg with
    | .ok p => pure p
    | .error e => throw <| IO.userError e.toString
  let serverCtx ← PluginHooks.ServerHookContext.create devPipeline.config distDir
  devPipeline.runConfigureServer serverCtx
  let pipelineRef ← IO.mkRef devPipeline
  let tailwindActiveRef ← IO.mkRef initRes.tailwindActive

  let watched0 ← collectWatchedFiles initRes.packages (some devPipeline.config)
  let (snap0, _) ← snapshotFiles watched0 {}

  let snapRef ← IO.mkRef snap0
  let pkgsRef ← IO.mkRef initRes.packages
  let cssShaRef ← IO.mkRef initRes.bundleCssSha256
  let wasmShaRef ← IO.mkRef initRes.wasmSha256
  let reloadRef ← IO.mkRef (1 : Nat)

  let mcpState ← Mcp.DevEndpoint.initState mcpActive projectDir initRes.app.name host port
    initRes.diags watched0.size
  Mcp.DevEndpoint.appendLog mcpState "info" "build"
    s!"Initial {platform} build ok ({initRes.wasmBytes} bytes wasm, tailwind={initRes.tailwindActive}, watching {watched0.size} files)"

  let mcpNote := if mcpActive then "MCP /_lakeport/mcp active" else "MCP disabled"
  let twNote := if initRes.tailwindActive then "Tailwind CSS v4 active" else "Tailwind off"
  let proxyRules ← serverCtx.proxyRulesRef.get
  IO.println s!"lakeport dev: ready -> http://{host}:{port} ({platform}, SSE /__lakeport_hmr, {mcpNote})"
  IO.println s!"  pipeline : {devPipeline.plugins.size} plugins ({twNote}, watching {watched0.size} files)"
  if !devPipeline.config.env.loadedFiles.isEmpty then
    IO.println s!"  env      : {", ".intercalate devPipeline.config.env.loadedFiles.toList} ({devPipeline.config.env.publicVars.size} public var(s))"
  if !proxyRules.isEmpty then
    let pDesc := proxyRules.toList.map fun r => s!"{r.pathPrefix} -> {r.target}"
    IO.println s!"  proxy    : {", ".intercalate pDesc}"

  let onBound : String → IO Unit := fun actualPortStr => do
    let actualPort := actualPortStr.toNat?.getD port.toNat
    Mcp.DevEndpoint.onSocketBound mcpState actualPort

  let runHmrHooks (evJson : Lean.Json) : IO (Option Lean.Json) := do
    let mut cur : Option Lean.Json := some evJson
    let hooks ← serverCtx.hmrBroadcastHooksRef.get
    for (_, fn) in hooks do
      if let some payload := cur then
        cur ← fn payload
    return cur

  -- Full rebuilds run off the serve loop, so the C server keeps answering HTTP/SSE
  -- (for example native clients polling their signed manifest) while Lean compiles.
  -- Edits seen during a build mark it dirty; exactly one follow-up build then runs.
  let benchTelemetryRef ← IO.mkRef ({ pollIntervalMs := devPollMs.toNat } : BenchTelemetry)
  let pendingRef ← IO.mkRef (none : Option (Task (Except IO.Error (Except CliError Build.BuildResult)) × String × Nat × UInt64))
  let dirtyRef ← IO.mkRef false
  let dirtyDetectMsRef ← IO.mkRef (0 : Nat)
  let startRebuild (detectMs : Nat := 0) : IO Unit := do
    let serial := (← reloadRef.get) + 1
    let tStartMono ← Ffi.nowMs
    -- A candidate never overwrites the files used by a previously announced module.
    let candidateRel := s!"__lakeport_generations/{serial}"
    let candidateDir := if platform == "web" then distDir / candidateRel else distDir
    let task ← IO.asTask (prio := .dedicated) (buildDev projectDir platform (some candidateDir) true androidKey)
    pendingRef.set (some (task, candidateRel, detectMs, tStartMono))
  let finishRebuild : Except CliError Build.BuildResult → String → Nat → UInt64 → IO String :=
      fun built candidateRel detectMs tStartMono => do
    let tPublishStart ← Ffi.nowMs
    match built with
    | .ok res =>
      if let some session ← nativeRef.get then
        let publication := (← publicationRef.get) + 1
        publicationRef.set publication
        let next ← NativeDev.publish session res publication
        nativeRef.set (some next)
      if let some session ← androidRef.get then
        let publication := (← publicationRef.get) + 1
        publicationRef.set publication
        let next ← NativeAndroidDev.publish session res publication
        androidRef.set (some next)
      pkgsRef.set res.packages
      tailwindActiveRef.set res.tailwindActive
      let prevCss ← cssShaRef.get
      let _ ← wasmShaRef.get
      cssShaRef.set res.bundleCssSha256
      wasmShaRef.set res.wasmSha256
      let nextReload := (← reloadRef.get) + 1
      reloadRef.set nextReload
      mcpState.reloadCountRef.set nextReload
      if platform == "web" then mcpState.wasmSwapCountRef.modify (· + 1)
      Mcp.DevEndpoint.recordBuildOutcome mcpState true res.diags none
      let mut events : Array String := #[]
      if res.bundleCssSha256 != prevCss then
        mcpState.cssSwapCountRef.modify (· + 1)
      let publication ← publicationRef.get
      let native ← nativeRef.get
      let wasmMsg := if platform == "web" then Lean.Json.mkObj [
        ("type", .str "wasm"), ("platform", .str platform), ("admitted", .bool false),
        ("url", .str s!"./{candidateRel}/wasm/app_lp2.js"),
        ("cssUrl", .str s!"./{candidateRel}/bundle.css"),
        ("reload", .num nextReload), ("sha256", .str res.wasmSha256)
      ] else Lean.Json.mkObj [
        ("type", .str "native-candidate"), ("platform", .str platform),
        ("admitted", .bool false), ("reload", .num nextReload),
        ("publication", .num publication),
        ("manifest", .str (native.map (fun s => (NativeDev.manifestPath s).toString) |>.getD "")),
        ("moduleSha256", .str (native.map (·.moduleSha) |>.getD ""))
      ]
      if let some finalEv ← runHmrHooks wasmMsg then
        events := events.push finalEv.compress
      let tPublishEnd ← Ffi.nowMs
      let cssLoadMs := phaseTimingMs res.phaseTimings "css:load"
      let lowerMs := phaseTimingMs res.phaseTimings "lower"
      let cssBundleMs := phaseTimingMs res.phaseTimings "css:bundle"
      let analyzeMs := cssLoadMs + lowerMs + cssBundleMs
      let leanMs := phaseTimingMs res.phaseTimings "lean"
      let wasmLinkTotalMs := phaseTimingMs res.phaseTimings "wasm:link"
      let rawCompileMs := extractObjectCompileMs res.reportJson
      let codegenMs := min rawCompileMs wasmLinkTotalMs
      let wasmMs := wasmLinkTotalMs - codegenMs
      let publishMs := (tPublishEnd - tPublishStart).toNat
      let totalMs := (tPublishEnd - tStartMono).toNat
      benchTelemetryRef.modify fun prev => {
        prev with
        epoch := max (prev.epoch + 1) nextReload
        pollIntervalMs := devPollMs.toNat
        hasRebuild := true
        kind := "wasm"
        ok := true
        detectMs
        transpileMs := lowerMs
        leanMs
        codegenMs
        wasmMs
        publishMs
        totalMs
        analyzeMs
        checkMs := leanMs
        compileMs := codegenMs
        linkMs := wasmMs
      }
      Mcp.DevEndpoint.appendLog mcpState "info" "hmr"
        s!"{platform} candidate reload=#{nextReload} ({strTake res.wasmSha256 12})"
      IO.println s!"[hmr] {platform} candidate reload=#{nextReload} ({strTake res.wasmSha256 12})"
      (← IO.getStdout).flush
      return "\n".intercalate events.toList
    | .error (.buildFailed diags phase) =>
      let tErrEnd ← Ffi.nowMs
      benchTelemetryRef.modify fun prev => {
        prev with
        pollIntervalMs := devPollMs.toNat
        failedRebuilds := prev.failedRebuilds + 1
        hasRebuild := true
        kind := s!"wasm-error:{phase}"
        ok := false
        detectMs
        transpileMs := 0
        leanMs := 0
        codegenMs := 0
        wasmMs := 0
        publishMs := 0
        totalMs := (tErrEnd - tStartMono).toNat
        analyzeMs := 0
        checkMs := 0
        compileMs := 0
        linkMs := 0
      }
      Mcp.DevEndpoint.recordBuildOutcome mcpState false diags (some phase)
      Mcp.DevEndpoint.appendLog mcpState "error" "build"
        s!"HMR rebuild failed in {phase} ({diags.size} diagnostic(s))"
      IO.eprintln s!"[hmr] rebuild failed in {phase}:"
      for d in diags do IO.eprintln ("  " ++ d.format)
      return ""
    | .error (.lockTimeout msg) =>
      let tErrEnd ← Ffi.nowMs
      benchTelemetryRef.modify fun prev => {
        prev with
        pollIntervalMs := devPollMs.toNat
        failedRebuilds := prev.failedRebuilds + 1
        hasRebuild := true
        kind := "lock-timeout"
        ok := false
        detectMs
        transpileMs := 0
        leanMs := 0
        codegenMs := 0
        wasmMs := 0
        publishMs := 0
        totalMs := (tErrEnd - tStartMono).toNat
        analyzeMs := 0
        checkMs := 0
        compileMs := 0
        linkMs := 0
      }
      let lockDiag : Diag := {
        file := "compile-lock", line := 1, col := 1,
        message := msg, code := "compile-lock-timeout", severity := "error"
      }
      Mcp.DevEndpoint.recordBuildOutcome mcpState false #[lockDiag] (some "flock")
      Mcp.DevEndpoint.appendLog mcpState "error" "build" s!"HMR rebuild {msg}"
      IO.eprintln s!"[hmr] {msg}"
      return ""
    | .error e =>
      let tErrEnd ← Ffi.nowMs
      benchTelemetryRef.modify fun prev => {
        prev with
        pollIntervalMs := devPollMs.toNat
        failedRebuilds := prev.failedRebuilds + 1
        hasRebuild := true
        kind := "wasm-error"
        ok := false
        detectMs
        transpileMs := 0
        leanMs := 0
        codegenMs := 0
        wasmMs := 0
        publishMs := 0
        totalMs := (tErrEnd - tStartMono).toNat
        analyzeMs := 0
        checkMs := 0
        compileMs := 0
        linkMs := 0
      }
      Mcp.DevEndpoint.appendLog mcpState "error" "build" s!"HMR rebuild error: {e}"
      IO.eprintln s!"[hmr] rebuild error: {e}"
      return ""

  let pushCssUpdate (reason : String) (detectMs : Nat := 0) (recordTelemetry : Bool := true) : IO String := do
    let tCssStart ← Ffi.nowMs
    match ← Build.rebundleCssDetailed projectDir (some distDir) platform with
    | .ok outcome =>
      let tCssBuilt ← Ffi.nowMs
      if let some session ← nativeRef.get then
        let publication := (← publicationRef.get) + 1
        publicationRef.set publication
        let next ← NativeDev.publish session { initRes with distDir } publication true
        nativeRef.set (some next)
      if let some session ← androidRef.get then
        let publication := (← publicationRef.get) + 1
        publicationRef.set publication
        let next ← NativeAndroidDev.publish session { initRes with distDir } publication true
        androidRef.set (some next)
      let prevCss ← cssShaRef.get
      cssShaRef.set outcome.cssSha256
      tailwindActiveRef.set outcome.tailwindActive
      let shortSha := strTake outcome.cssSha256 12
      if platform == "web" then mcpState.cssSwapCountRef.modify (· + 1)
      Mcp.DevEndpoint.recordBuildOutcome mcpState true #[] none
      let twTag := if outcome.tailwindActive then " [tailwind v4]" else ""
      Mcp.DevEndpoint.appendLog mcpState "info" "hmr"
        s!"CSS hot-swap published ({shortSha}, prev={strTake prevCss 8}, {outcome.elapsedMs}ms{twTag}) — {reason}"
      IO.println s!"[hmr] css hot-swap ({outcome.elapsedMs}ms{twTag}, {shortSha}) — {reason}"
      (← IO.getStdout).flush
      let msg := Lean.Json.mkObj [
        ("type", .str "css"),
        ("sha256", .str outcome.cssSha256),
        ("tailwind", .bool outcome.tailwindActive),
        ("elapsedMs", .num outcome.elapsedMs)
      ]
      let outEv ← match ← runHmrHooks msg with
        | some finalMsg => pure finalMsg.compress
        | none => pure ""
      let tCssPubEnd ← Ffi.nowMs
      if recordTelemetry then
        let curReload ← reloadRef.get
        benchTelemetryRef.modify fun prev => {
          prev with
          epoch := max (prev.epoch + 1) curReload
          pollIntervalMs := devPollMs.toNat
          hasRebuild := true
          kind := "css"
          ok := true
          detectMs
          transpileMs := 0
          leanMs := 0
          codegenMs := 0
          wasmMs := 0
          publishMs := (tCssPubEnd - tCssBuilt).toNat
          totalMs := (tCssPubEnd - tCssStart).toNat
          analyzeMs := outcome.elapsedMs
          checkMs := 0
          compileMs := 0
          linkMs := 0
        }
      return outEv
    | .error (.buildFailed diags _) =>
      let tCssErrEnd ← Ffi.nowMs
      if recordTelemetry then
        benchTelemetryRef.modify fun prev => {
          prev with
          pollIntervalMs := devPollMs.toNat
          failedRebuilds := prev.failedRebuilds + 1
          hasRebuild := true
          kind := "css-error"
          ok := false
          detectMs
          transpileMs := 0
          leanMs := 0
          codegenMs := 0
          wasmMs := 0
          publishMs := 0
          totalMs := (tCssErrEnd - tCssStart).toNat
          analyzeMs := 0
          checkMs := 0
          compileMs := 0
          linkMs := 0
        }
      Mcp.DevEndpoint.recordBuildOutcome mcpState false diags (some "css")
      Mcp.DevEndpoint.appendLog mcpState "error" "hmr"
        s!"CSS hot-swap failed ({diags.size} diagnostic(s))"
      for d in diags do IO.eprintln d.format
      return ""
    | .error e =>
      let tCssErrEnd ← Ffi.nowMs
      if recordTelemetry then
        benchTelemetryRef.modify fun prev => {
          prev with
          pollIntervalMs := devPollMs.toNat
          failedRebuilds := prev.failedRebuilds + 1
          hasRebuild := true
          kind := "css-error"
          ok := false
          detectMs
          transpileMs := 0
          leanMs := 0
          codegenMs := 0
          wasmMs := 0
          publishMs := 0
          totalMs := (tCssErrEnd - tCssStart).toNat
          analyzeMs := 0
          checkMs := 0
          compileMs := 0
          linkMs := 0
        }
      Mcp.DevEndpoint.appendLog mcpState "error" "hmr" s!"CSS hot-swap error: {e}"
      IO.eprintln s!"[hmr] css error: {e}"
      return ""

  let onPoll : String → IO String := fun sseCountStr => do
    if let some session ← nativeRef.get then
      if let some child := session.child then
        if let some code ← child.tryWait then
          -- tryWait reaps on POSIX. Transfer the terminal status once; cleanup
          -- must not try to wait on the already-reaped process again.
          nativeRef.set (some { session with child := none })
          nativeExitRef.set (some code)
          Mcp.DevEndpoint.appendLog mcpState (if code == 0 then "info" else "error") "native"
            s!"Resident native host exited ({code}); stopping dev server, no relaunch"
          return "__STOP__"
    if let some nSse := sseCountStr.toNat? then
      mcpState.activeClientsRef.set nSse
    if let some sf := stopFlagFile then
      if ← sf.pathExists then
        Toolchain.requestCompileLockCancel
        Mcp.DevEndpoint.appendLog mcpState "info" "server" "Stop flag detected; shutting down dev server"
        return "__STOP__"
    try
      let curPipeline ← pipelineRef.get
      if let some (task, candidateRel, detectMs, tStartMono) ← pendingRef.get then
        let tScan0 ← Ffi.nowMs
        let (nextSnap, changed) ← snapshotFiles (← collectWatchedFiles (← pkgsRef.get) (some curPipeline.config)) (← snapRef.get)
        let tScan1 ← Ffi.nowMs
        snapRef.set nextSnap
        if !changed.isEmpty then
          dirtyRef.set true
          dirtyDetectMsRef.set (tScan1 - tScan0).toNat
        if !(← IO.hasFinished task) then return ""
        pendingRef.set none
        let out ← finishRebuild (← IO.ofExcept task.get) candidateRel detectMs tStartMono
        if ← dirtyRef.get then
          dirtyRef.set false
          let queuedDetectMs ← dirtyDetectMsRef.get
          dirtyDetectMsRef.set 0
          startRebuild queuedDetectMs
        return out
      let tDetect0 ← Ffi.nowMs
      let pkgs ← pkgsRef.get
      let files ← collectWatchedFiles pkgs (some curPipeline.config)
      mcpState.watchedCountRef.set files.size
      let prevSnap ← snapRef.get
      let (nextSnap, changed) ← snapshotFiles files prevSnap
      let tDetect1 ← Ffi.nowMs
      if changed.isEmpty then
        snapRef.set nextSnap
        return ""
      snapRef.set nextSnap
      let detectMs := (tDetect1 - tDetect0).toNat

      let hmrCtx : PluginHooks.HmrContext := {
        changedFiles := changed.map System.FilePath.mk
        target := platform
        distDir
        config := curPipeline.config
        previousCssSha := ← cssShaRef.get
      }
      let action ← match ← curPipeline.runHandleHotUpdate hmrCtx with
        | .ok a => pure a
        | .error e =>
          Mcp.DevEndpoint.appendLog mcpState "error" "hmr" s!"handleHotUpdate error: {e}"
          IO.eprintln s!"[hmr] handleHotUpdate error: {e}"
          pure (.fullRebuild "fallback after hook error" changed)

      match action with
      | .ignore _ => return ""
      | .customEvent evJson =>
        match ← runHmrHooks evJson with
        | some finalEv => return finalEv.compress
        | none => return ""
      | .cssOnly reason _ =>
        return ← pushCssUpdate reason detectMs true
      | .fullRebuild _ _ =>
        -- If Tailwind is active and a `.lp` or `.css` file changed, eagerly push updated Tailwind CSS
        -- in milliseconds while Lean compiles in the background.
        let mut eagerCssEvent := ""
        let twOn ← tailwindActiveRef.get
        let touchesLpOrCss := changed.any fun p => p.endsWith ".lp" || p.endsWith ".css"
        if twOn && touchesLpOrCss then
          let prevCss ← cssShaRef.get
          let ev ← pushCssUpdate "incremental Tailwind CSS pre-push before Lean rebuild" detectMs false
          let nextCss ← cssShaRef.get
          if nextCss != prevCss then
            eagerCssEvent := ev
        startRebuild detectMs
        return eagerCssEvent
    catch e =>
      Mcp.DevEndpoint.appendLog mcpState "error" "server" s!"Watcher error: {e}"
      IO.eprintln s!"[hmr] watcher error: {e}"
      return ""

  let onHttp : String → IO String := fun reqJsonRaw => do
    match Lean.Json.parse reqJsonRaw with
    | .error _ => return "000\n\n"
    | .ok reqJson =>
      if let .ok nSse := reqJson.getObjValAs? Nat "sseClients" then
        mcpState.activeClientsRef.set nSse
      let path := (reqJson.getObjValAs? String "path").toOption.getD ""
      if path == "/_lakeport/bench-telemetry" then
        let method := ((reqJson.getObjValAs? String "method").toOption.getD "GET").toUpper
        if method != "GET" && method != "HEAD" then
          return "405\napplication/json\n{\"error\":\"method not allowed\"}"
        let bt ← benchTelemetryRef.get
        return s!"200\napplication/json\n{bt.toJson.compress}"
      if path.startsWith "/_lakeport/" then
        return ← Mcp.DevEndpoint.handleHttpRequest mcpState reqJsonRaw
      let mws ← serverCtx.middlewaresRef.get
      if mws.isEmpty then
        return "000\n\n"
      let method := ((reqJson.getObjValAs? String "method").toOption.getD "GET").toUpper
      let target := (reqJson.getObjValAs? String "target").toOption.getD path
      let rawHeaders := (reqJson.getObjValAs? String "headers").toOption.getD ""
      let body := (reqJson.getObjValAs? String "body").toOption.getD ""
      let mwReq : PluginHooks.ServerMiddlewareReq := {
        method
        target
        path
        headers := parseRawHttpHeaders rawHeaders
        body
      }
      for (_, mw) in mws do
        if let some resp ← mw mwReq then
          return formatMiddlewareWireReply resp
      return "000\n\n"

  Toolchain.clearCompileLockCancel
  try
    if let some session ← androidRef.get then NativeAndroidDev.report session initRes
    if let some session ← nativeRef.get then
      let willStop ← match stopFlagFile with
        | some path => path.pathExists
        | none => pure false
      let started ← NativeDev.start session initRes (!willStop)
      nativeRef.set (some started)
    Ffi.devServeExt distDir.toString host port 1 (if mcpActive then 1 else 0) devPollMs readyPortFile
      onBound onPoll onHttp
  finally
    Toolchain.requestCompileLockCancel
    try
      if let some (task, _, _, _) ← pendingRef.get then
        pendingRef.set none
        let _ ← IO.wait task
    finally
      try
        if let some session ← nativeRef.get then NativeDev.stop session
      catch _ => pure ()
      try
        Mcp.DevEndpoint.cleanupState mcpState
      catch _ => pure ()
      Toolchain.clearCompileLockCancel
  if let some code ← nativeExitRef.get then
    if code != 0 then throw <| IO.userError s!"resident native host exited ({code})"

end LakeportCli.DevServer
