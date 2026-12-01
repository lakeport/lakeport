import Lean.Data.Json
import Std.Net.Addr
import Std.Internal.UV.TCP
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Toml
import LakeportCli.Config
import LakeportCli.Assets
import LakeportCli.Tailwind
import LakeportCli.PluginHooks
import LakeportCli.Progress

/-!
# `LakeportCli.Pipeline` — Vite-Style Build & Dev Lifecycle Orchestrator

Coordinates ordered plugins (`pre` → `normal` → `post`, filtered by `serve`/`build`) across:
1. `config` / `configResolved`
2. `resolveId` / `load` / `transform`
3. `cssTransform` (`@import` bundling + turnkey Tailwind CSS v4.3.5 + external CSS transforms)
4. `configureServer` (dev server HTTP middleware, `dev.proxy` reverse proxy, HMR hooks)
5. `optimizeBundle` (clean extension slot for size/cache/linker optimizer plugins)
6. `generateBundle` / `writeBundle`
7. `handleHotUpdate` (targeted CSS-only vs full HMR invalidation)

Also tracks per-phase timings for clean formatted CLI output and `build-manifest.json`.
-/

namespace LakeportCli.Pipeline

open LakeportCli.PluginHooks

/-! ## 1. Phase Timings & Clean Terminal Formatting -/

structure PhaseTiming where
  phase : String
  durationMs : Nat
  detail : String := ""
  deriving Repr, Inhabited, BEq

def PhaseTiming.toJson (p : PhaseTiming) : Lean.Json :=
  Lean.Json.mkObj [
    ("phase", .str p.phase),
    ("duration_ms", .num p.durationMs),
    ("detail", .str p.detail)
  ]

def formatMs (ms : Nat) : String :=
  if ms < 1000 then s!"{ms}ms"
  else
    let tenths := (ms + 50) / 100
    s!"{tenths / 10}.{tenths % 10}s"

def formatPhaseLine (p : PhaseTiming) : String :=
  let pad := if p.phase.length < 12 then String.ofList (List.replicate (12 - p.phase.length) ' ') else " "
  let dur := formatMs p.durationMs
  let durPad := if dur.length < 8 then String.ofList (List.replicate (8 - dur.length) ' ') else " "
  let dtl := if p.detail.isEmpty then "" else s!" ({p.detail})"
  s!"  ✓ {p.phase}{pad}{durPad}{dur}{dtl}"

def formatPhaseReport (timings : Array PhaseTiming) : String :=
  "\n".intercalate (timings.toList.map formatPhaseLine)

/-! ## 2. Plugin Ordering (`pre` → `normal` → `post`) -/

/-- Filter plugins by `apply` matching `command` (`"serve"` vs `"build"`/`"check"`) and stably order
    `pre` → `normal` → `post` (Vite/Rollup ordering semantics). -/
def sortPlugins (plugins : Array BuildPlugin) (command : String) : Array BuildPlugin := Id.run do
  let active := plugins.filter fun p => p.apply.matchesCommand command
  let pre := active.filter fun p => p.enforce == .pre
  let normal := active.filter fun p => p.enforce == .normal
  let post := active.filter fun p => p.enforce == .post
  return pre ++ normal ++ post

/-! ## 3. Built-in Lean Plugins -/

private def isIdentChar (c : Char) : Bool :=
  c.isAlphanum || c == '_' || c == '$'

/-- Replace `needle` with `replacement` only on token boundaries (avoiding partial identifier corruption). -/
def replaceDefineToken (text needle replacement : String) : String := Id.run do
  if needle.isEmpty then return text
  let parts := text.splitOn needle
  if parts.length <= 1 then return text
  let nChars := needle.toList
  let needLeftBoundary := match nChars.head? with | some c => isIdentChar c | none => false
  let needRightBoundary := match nChars.getLast? with | some c => isIdentChar c | none => false
  let mut out := parts[0]!
  for i in [1:parts.length] do
    let prev := out
    let next := parts[i]!
    let leftOk := !needLeftBoundary || match prev.toList.getLast? with
      | some c => !isIdentChar c
      | none => true
    let rightOk := !needRightBoundary || match next.toList.head? with
      | some c => !isIdentChar c
      | none => true
    if leftOk && rightOk then
      out := out ++ replacement ++ next
    else
      out := out ++ needle ++ next
  return out

/-- Built-in `pre` plugin: virtual modules, `resolve.alias`, and `?url`/`?raw`/`?inline` query splitting. -/
def aliasResolvePlugin : BuildPlugin := {
  name := "lakeport:alias-resolve"
  enforce := .pre
  apply := .both
  resolveId := some fun cfg inp => do
    if inp.source.startsWith "virtual:lakeport-" then
      return .ok (some { id := inp.source, virtual := true, query := inp.query })
    let (cleanSrc, parsedQuery) := Assets.splitAssetQuery inp.source
    let effQuery := inp.query.orElse (fun _ => parsedQuery)
    match Config.applyAliases cfg.aliases cfg.root cleanSrc with
    | some aliased =>
      return .ok (some { id := aliased, query := effQuery })
    | none =>
      if cleanSrc.startsWith "./" || cleanSrc.startsWith "../" then
        let baseDir := match inp.importer with
          | some imp => (System.FilePath.mk imp).parent.getD cfg.root
          | none => cfg.root
        let resolved := (baseDir / cleanSrc).toString
        return .ok (some { id := resolved, query := effQuery })
      else if effQuery.isSome then
        let resolved := if cleanSrc.startsWith "/" then cleanSrc else (cfg.root / cleanSrc).toString
        return .ok (some { id := resolved, query := effQuery })
      else
        return .ok none
}

/-- Built-in `pre` plugin: `.env` loading, strict `LAKEPORT_PUBLIC_*` isolation, virtual env module, and `define` replacement. -/
def envDefinePlugin : BuildPlugin := {
  name := "lakeport:env-define"
  enforce := .pre
  apply := .both
  config := some fun cfg => do
    let envLoaded ← Assets.loadEnvFiles cfg.root cfg.env
    let pubDefs := Assets.publicEnvDefines envLoaded
    -- User explicit `define` wins over auto-generated public env defines
    let mut mergedDefs := pubDefs
    for (k, v) in cfg.define do
      mergedDefs := mergedDefs.filter (fun (ek, _) => ek != k)
      mergedDefs := mergedDefs.push (k, v)
    return .ok { cfg with env := envLoaded, define := mergedDefs }

  load := some fun cfg idStr => do
    if idStr == "virtual:lakeport-env" then
      let pairs := cfg.env.publicVars.toList.map fun (k, v) => (k, Lean.Json.str v)
      let j := Lean.Json.mkObj ([
        ("MODE", .str cfg.env.mode),
        ("DEV", .bool (cfg.env.mode == "development")),
        ("PROD", .bool (cfg.env.mode == "production"))
      ] ++ pairs)
      return .ok (some { code := j.pretty 2, contentType := some "application/json" })
    else if idStr == "virtual:lakeport-config" then
      return .ok (some { code := cfg.toPublicJson.pretty 2, contentType := some "application/json" })
    else
      return .ok none

  transform := some fun cfg code idStr => do
    if cfg.define.isEmpty then
      return .ok none
    let isTextTarget :=
      idStr.endsWith ".lp" || idStr.endsWith ".svg" || idStr.endsWith ".json" ||
      idStr.endsWith ".toml" || idStr.endsWith ".html"
    if !isTextTarget then
      return .ok none
    let mut cur := code
    for (k, v) in cfg.define do
      cur := replaceDefineToken cur k v
    if cur == code then
      return .ok none
    else
      return .ok (some { code := cur })
}

/-- Built-in `normal` plugin: asset query loaders (`?url`, `?raw`, `?inline`) and `.json`/`.toml`/`.svg` preprocessing. -/
def dataAssetsPlugin : BuildPlugin := {
  name := "lakeport:data-assets"
  enforce := .normal
  apply := .both
  load := some fun cfg idStr => do
    let (cleanPath, queryOpt) := Assets.splitAssetQuery idStr
    let fp := System.FilePath.mk cleanPath
    match queryOpt with
    | some q =>
      match ← Assets.loadAssetWithQuery cfg.root cfg.assets fp q with
      | .ok (content, ct) => return .ok (some { code := content, contentType := some ct })
      | .error e => return .error e
    | none =>
      if cleanPath.endsWith ".toml" && (← fp.pathExists) then
        match ← Toml.parseTomlFile fp with
        | .ok j => return .ok (some { code := j.pretty 2, contentType := some "application/json" })
        | .error e => return .error (.projectError e)
      else if cleanPath.endsWith ".json" && (← fp.pathExists) then
        let txt ← IO.FS.readFile fp
        match Lean.Json.parse txt with
        | .ok j => return .ok (some { code := j.compress, contentType := some "application/json" })
        | .error e => return .error (.projectError s!"{cleanPath}: invalid JSON: {e}")
      else if cleanPath.endsWith ".svg" && (← fp.pathExists) then
        let txt ← IO.FS.readFile fp
        return .ok (some { code := txt, contentType := some "image/svg+xml" })
      else
        return .ok none
}

/-! ### CSS `@import` Bundling Plugin -/

private def parseCssImportLine? (line : String) : Option String := Id.run do
  let t := strTrim line
  if !t.startsWith "@import " then return none
  let rest := strTrimStart (strDrop t 8)
  let raw :=
    if rest.startsWith "url(" then
      let inner := strTrim (strDrop rest 4)
      let inner := strTakeWhile inner (· != ')')
      strTrim inner
    else rest
  if raw.startsWith "\"" then
    match (strDrop raw 1).splitOn "\"" with
    | p :: _ => some p
    | [] => none
  else if raw.startsWith "'" then
    match (strDrop raw 1).splitOn "'" with
    | p :: _ => some p
    | [] => none
  else
    none

private partial def bundleCssImportsRec (cssText : String) (baseDir : System.FilePath)
    (stack : Array String) (depsRef : IO.Ref (Array System.FilePath)) : IO (Except CliError String) := do
  let mut outLines : Array String := #[]
  for line in cssText.splitOn "\n" do
    match parseCssImportLine? line with
    | none => outLines := outLines.push line
    | some target =>
      -- Keep Tailwind imports and remote URLs intact for downstream plugins / browsers
      if target == "tailwindcss" || target.startsWith "tailwindcss/" ||
          target.startsWith "http://" || target.startsWith "https://" || target.startsWith "//" then
        outLines := outLines.push line
      else if target.startsWith "./" || target.startsWith "../" then
        let resolved ← try IO.FS.realPath (baseDir / target) catch _ => pure (baseDir / target)
        let key := resolved.toString
        if stack.contains key then
          return .error (.cssError key 1 1 s!"cyclic CSS @import detected: {key}")
        if !(← resolved.pathExists) || (← resolved.isDir) then
          return .error (.cssError key 1 1 s!"CSS @import target not found: {target} (resolved {key})")
        depsRef.modify fun ds => if ds.any (·.toString == key) then ds else ds.push resolved
        let importedText ← IO.FS.readFile resolved
        let childDir := resolved.parent.getD baseDir
        match ← bundleCssImportsRec importedText childDir (stack.push key) depsRef with
        | .error e => return .error e
        | .ok inlined =>
          outLines := outLines.push s!"/* @import \"{target}\" */"
          outLines := outLines.push inlined
      else
        outLines := outLines.push line
  return .ok ("\n".intercalate outLines.toList)

/-- Built-in `pre` CSS plugin: bundles relative `@import "./..."` stylesheets with cycle detection. -/
def cssImportsPlugin : BuildPlugin := {
  name := "lakeport:css-imports"
  enforce := .pre
  apply := .both
  cssTransform := some fun cfg inp => do
    if !cfg.css.bundleImports then
      return .ok none
    let baseDir := match inp.sourcePath with
      | some sp => sp.parent.getD cfg.root
      | none => cfg.root
    let initStack := match inp.sourcePath with
      | some sp => #[sp.toString]
      | none => #[]
    let depsRef ← IO.mkRef (#[] : Array System.FilePath)
    match ← bundleCssImportsRec inp.code baseDir initStack depsRef with
    | .error e => return .error e
    | .ok bundled =>
      let deps ← depsRef.get
      if deps.isEmpty then
        return .ok none
      else
        return .ok (some {
          code := bundled
          generatedBy := some "lakeport:css-imports"
          dependencies := deps
        })
}

/-- Built-in `normal` plugin: turnkey zero-config Tailwind CSS v4.3.5 compilation & CSS-only HMR routing. -/
def tailwindV4Plugin : BuildPlugin := {
  name := "lakeport:tailwind-v4"
  enforce := .normal
  apply := .both
  cssTransform := some fun cfg inp => do
    if inp.kind != "global" && inp.kind != "tailwind" then
      return .ok none
    let forceOff := cfg.css.tailwind.enabled == some false
    if forceOff then
      return .ok none
    let shouldRun := cfg.css.tailwind.enabled == some true || Tailwind.cssUsesTailwind inp.code
    if !shouldRun then
      return .ok none
    match ← Progress.withWorkHeartbeat "css:load" "tailwindcss" "" (Tailwind.compileTailwind cfg inp.code inp.sourcePath inp.srcDirs inp.buildDir) with
    | .error e => return .error e
    | .ok res =>
      return .ok (some {
        code := res.css
        map := res.sourceMap
        generatedBy := some s!"tailwindcss@{res.version}"
        dependencies := res.scannedFiles
        warnings := res.warnings
        metadata := some res.toJson
      })

  handleHotUpdate := some fun ctx => do
    if !ctx.config.dev.hmrCssOnly then
      return .ok none
    if ctx.changedFiles.isEmpty then
      return .ok (some (.ignore "no files changed"))
    let allCss := ctx.changedFiles.all fun p => p.toString.endsWith ".css"
    if allCss then
      return .ok (some (.cssOnly "CSS stylesheet edited (hot-swap without Lean rebuild)" (ctx.changedFiles.map (·.toString))))
    return .ok none
}

/-! ### Dev Server HTTP Reverse Proxy Plugin (`dev.proxy`) -/

/-- Parse `http://host[:port][basePath]` into `(host, port, basePath)`. -/
def parseHttpOrigin (url : String) : Option (String × UInt32 × String) := do
  if !url.startsWith "http://" then
    none
  let stripped := strDrop url 7
  let (authority, basePath) :=
    match stripped.splitOn "/" with
    | [] => ("", "")
    | auth :: rest =>
      let bp := if rest.isEmpty then "" else "/" ++ "/".intercalate rest
      (auth, if bp == "/" then "" else bp)
  if authority.isEmpty then
    none
  let (rawHost, port) ←
    match authority.splitOn ":" with
    | [h] => some (h, (80 : UInt32))
    | [h, pStr] =>
      match pStr.toNat? with
      | some n => if n > 0 && n <= 65535 then some (h, UInt32.ofNat n) else none
      | none => none
    | _ => none
  let host := if rawHost == "localhost" then "127.0.0.1" else rawHost
  pure (host, port, basePath)

/-- Compute upstream request target from `rule` and incoming raw request `target` (preserving query string). -/
def computeProxyTarget (rule : Config.ProxyRule) (rawTarget : String) (basePath : String) : String :=
  let (pathPart, queryPart) :=
    match rawTarget.splitOn "?" with
    | [p] => (p, "")
    | p :: rest => (p, "?" ++ "?".intercalate rest)
    | [] => ("/", "")
  let rewrittenPath :=
    match rule.rewritePrefix with
    | some repl =>
      if pathPart.startsWith rule.pathPrefix then
        let tail := strDrop pathPart rule.pathPrefix.length
        let joined := repl ++ tail
        if joined.isEmpty then "/" else if joined.startsWith "/" then joined else "/" ++ joined
      else pathPart
    | none => pathPart
  let fullPath :=
    if basePath.isEmpty then rewrittenPath
    else
      let bp := if basePath.endsWith "/" then strTake basePath (basePath.length - 1) else basePath
      bp ++ (if rewrittenPath.startsWith "/" then rewrittenPath else "/" ++ rewrittenPath)
  fullPath ++ queryPart

private def extractHeaderValue (rawHeaders : String) (name : String) : Option String :=
  let needle := name.toLower
  (rawHeaders.splitOn "\n").findSome? fun rawLine =>
    let line := rawLine.replace "\r" ""
    match line.splitOn ":" with
    | k :: vs => if (strTrim k).toLower == needle then some (strTrim (":".intercalate vs)) else none
    | [] => none

/-- Match a request path against `rule.pathPrefix` (exact or segment-boundary `/` match). -/
def proxyRuleMatches (rule : Config.ProxyRule) (path : String) : Bool :=
  path == rule.pathPrefix ||
  (rule.pathPrefix.endsWith "/" && path.startsWith rule.pathPrefix) ||
  path.startsWith (rule.pathPrefix ++ "/")

private def parseHexNat (s : String) : Option Nat := Id.run do
  let trimmed := strTrim s
  if trimmed.isEmpty then return none
  let mut acc : Nat := 0
  for c in trimmed.toList do
    if c == ';' || c == ' ' || c == '\t' then break
    let d : Option Nat :=
      if '0' ≤ c && c ≤ '9' then some (c.toNat - '0'.toNat)
      else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 'a'.toNat + 10)
      else if 'A' ≤ c && c ≤ 'F' then some (c.toNat - 'A'.toNat + 10)
      else none
    match d with
    | none => return none
    | some v =>
      if acc > 0x1000000 then return none
      acc := acc * 16 + v
  return some acc

private def findCrlfPos (b : ByteArray) (start : Nat) : Option Nat := Id.run do
  if start + 1 >= b.size then return none
  for i in [start:b.size - 1] do
    if b.get! i == 13 && b.get! (i + 1) == 10 then
      return some i
  return none

private def findHeaderEndBytes (b : ByteArray) : Option Nat := Id.run do
  if b.size < 4 then return none
  for i in [0:b.size - 3] do
    if b.get! i == 13 && b.get! (i + 1) == 10 && b.get! (i + 2) == 13 && b.get! (i + 3) == 10 then
      return some i
  return none

/-- Decode RFC 9112 `Transfer-Encoding: chunked` body bytes. -/
def decodeChunkedBody (raw : ByteArray) : Option ByteArray := Id.run do
  let mut pos : Nat := 0
  let mut out : ByteArray := .empty
  while pos < raw.size do
    let some lineEnd := findCrlfPos raw pos | return none
    let lineStr := (String.fromUTF8? (raw.extract pos lineEnd)).getD ""
    let some chunkSz := parseHexNat lineStr | return none
    pos := lineEnd + 2
    if chunkSz == 0 then
      return some out
    if pos + chunkSz + 2 > raw.size then return none
    if out.size + chunkSz > 16 * 1024 * 1024 then return none
    out := out ++ raw.extract pos (pos + chunkSz)
    pos := pos + chunkSz
    if raw.get! pos != 13 || raw.get! (pos + 1) != 10 then return none
    pos := pos + 2
  return none

private def awaitUv {α : Type} [Nonempty α] (p : IO.Promise (Except IO.Error α)) : IO α := do
  match ← IO.wait p.result! with
  | .ok v => pure v
  | .error e => throw e

/-- Pure-Lean HTTP/1.1 client for `dev.proxy` supporting both `Content-Length` and `Transfer-Encoding: chunked`. -/
private def proxyHttpForward (host : String) (port : UInt32) (method upstreamPath extraHdrs body : String)
    (timeoutMs : UInt32) : IO Ffi.HttpResponse := do
  let some ip := Std.Net.IPv4Addr.ofString host
    | return ← Ffi.httpRequest host port method upstreamPath extraHdrs body timeoutMs
  let bodyBytes := body.toUTF8
  let mut reqText := s!"{method} {upstreamPath} HTTP/1.1\r\n"
  if !(extraHdrs.toLower.splitOn "host:").length.ble 1 then
    pure ()
  else
    let hostVal := if port == 80 then host else s!"{host}:{port}"
    reqText := reqText ++ s!"Host: {hostVal}\r\n"
  reqText := reqText ++ extraHdrs
  if bodyBytes.size > 0 then
    reqText := reqText ++ s!"Content-Length: {bodyBytes.size}\r\n"
  reqText := reqText ++ "Connection: close\r\n\r\n"
  let sock ← Std.Internal.UV.TCP.Socket.new
  awaitUv (← sock.connect (.v4 { addr := ip, port := port.toUInt16 }))
  let payload := if bodyBytes.size > 0 then #[reqText.toUTF8, bodyBytes] else #[reqText.toUTF8]
  awaitUv (← sock.send payload)
  let mut resp : ByteArray := .empty
  while resp.size < 16 * 1024 * 1024 do
    match ← awaitUv (← sock.recv? 16384) with
    | none => break
    | some chunk =>
      if chunk.isEmpty then break
      resp := resp ++ chunk
  try awaitUv (← sock.shutdown) catch _ => pure ()
  let some hdrEnd := findHeaderEndBytes resp
    | throw <| IO.userError "proxy upstream returned incomplete HTTP headers"
  let hdrAll := (String.fromUTF8? (resp.extract 0 hdrEnd)).getD ""
  let lines := hdrAll.splitOn "\r\n"
  let statusLine := lines.head?.getD ""
  let statusCode : Nat ← match (statusLine.splitOn " ").filter (!·.isEmpty) with
    | _ :: codeStr :: _ =>
      match codeStr.toNat? with
      | some c => pure c
      | none => throw <| IO.userError s!"proxy upstream malformed status line: {statusLine}"
    | _ => throw <| IO.userError s!"proxy upstream malformed status line: {statusLine}"
  let rawHdrs := "\r\n".intercalate (lines.drop 1)
  let rawBody := resp.extract (hdrEnd + 4) resp.size
  let teVal := (extractHeaderValue rawHdrs "transfer-encoding").map (·.toLower)
  let finalBodyBytes : ByteArray ←
    if method == "HEAD" || statusCode == 204 || statusCode == 304 then
      pure .empty
    else if teVal.any (fun s => (s.splitOn "chunked").length > 1) then
      match decodeChunkedBody rawBody with
      | some dec => pure dec
      | none => throw <| IO.userError "proxy upstream malformed chunked response body"
    else
      pure rawBody
  return {
    status := statusCode
    headers := rawHdrs
    body := (String.fromUTF8? finalBodyBytes).getD ""
  }

/-- Forward one HTTP request through a matching `ProxyRule`. -/
def forwardProxyRequest (rule : Config.ProxyRule) (req : ServerMiddlewareReq) : IO ServerMiddlewareResp := do
  let some (host, port, basePath) := parseHttpOrigin rule.target | return {
    status := 502
    contentType := "application/json; charset=utf-8"
    body := Lean.Json.mkObj [
      ("error", .str "bad_proxy_target"),
      ("message", .str s!"Invalid proxy target '{rule.target}' (expected http://<host>[:port])")
    ] |>.compress
  }
  let upstreamPath := computeProxyTarget rule req.target basePath
  let mut hdrLines : Array String := #[]
  for (k, v) in req.headers do
    let kl := k.toLower
    if kl == "host" || kl == "connection" || kl == "content-length" || kl == "transfer-encoding" then
      continue
    hdrLines := hdrLines.push s!"{k}: {v}"
  if rule.changeOrigin then
    let hostVal := if port == 80 then host else s!"{host}:{port}"
    hdrLines := hdrLines.push s!"Host: {hostVal}"
  for (k, v) in rule.headers do
    hdrLines := hdrLines.push s!"{k}: {v}"
  let extraHdrs := if hdrLines.isEmpty then "" else "\r\n".intercalate hdrLines.toList ++ "\r\n"
  try
    let resp ← proxyHttpForward host port req.method upstreamPath extraHdrs req.body rule.timeoutMs
    let ct := (extractHeaderValue resp.headers "content-type").getD "application/octet-stream"
    return {
      status := resp.status
      contentType := ct
      body := resp.body
    }
  catch e =>
    return {
      status := 502
      contentType := "application/json; charset=utf-8"
      body := Lean.Json.mkObj [
        ("error", .str "proxy_upstream_error"),
        ("target", .str rule.target),
        ("upstreamPath", .str upstreamPath),
        ("message", .str e.toString)
      ] |>.compress
    }

/-- Built-in `serve`-only plugin: registers `dev.proxy` reverse-proxy middleware. -/
def devProxyPlugin : BuildPlugin := {
  name := "lakeport:dev-proxy"
  enforce := .normal
  apply := .serve
  configureServer := some fun srvCtx => do
    srvCtx.useMiddleware "lakeport:dev-proxy" fun req => do
      let rules ← srvCtx.proxyRulesRef.get
      -- Longest prefix wins
      let sorted := rules.qsort fun a b => a.pathPrefix.length > b.pathPrefix.length
      for rule in sorted do
        if proxyRuleMatches rule req.path then
          return some (← forwardProxyRequest rule req)
      return none
}

/-- Built-in `post` plugin: records pipeline metadata and writes extra plugin-emitted files cleanly. -/
def bundleManifestPlugin : BuildPlugin := {
  name := "lakeport:bundle-manifest"
  enforce := .post
  apply := .both
  generateBundle := some fun cfg bundle => do
    let pubKeys := cfg.env.publicVars.map (·.1)
    let next := bundle.setMeta "pipeline" (Lean.Json.mkObj [
      ("mode", .str cfg.mode),
      ("target", .str cfg.target),
      ("release", .bool cfg.release),
      ("publicEnvKeys", .arr (pubKeys.map .str))
    ])
    return .ok next
  writeBundle := some fun _ bundle => do
    let realDist ← try IO.FS.realPath bundle.distDir catch _ => pure bundle.distDir
    let distNorm := Toolchain.normPathForCompare realDist.toString
    let distPfx := if distNorm.endsWith "/" then distNorm else distNorm ++ "/"
    for (relPath, content) in bundle.extraFiles do
      if relPath.isEmpty || relPath.startsWith "/" || (relPath.splitOn "..").length > 1 || (relPath.splitOn "\\").length > 1 then
        return .error (.buildFailed #[{
          file := relPath, line := 1, col := 1,
          message := s!"plugin emitFile path '{relPath}' escapes distDir",
          code := "plugin"
        }] "writeBundle")
      let dst := bundle.distDir / relPath
      if let some par := dst.parent then
        IO.FS.createDirAll par
      IO.FS.writeFile dst content
      let realDst ← try IO.FS.realPath dst catch _ => pure dst
      if !(Toolchain.normPathForCompare realDst.toString).startsWith distPfx then
        IO.FS.removeFile dst
        return .error (.buildFailed #[{
          file := relPath, line := 1, col := 1,
          message := s!"plugin emitFile resolved outside distDir: {realDst}",
          code := "plugin"
        }] "writeBundle")
    return .ok ()
}

/-- Default built-in plugin stack powering Lakeport's Vite-style lifecycle. -/
def builtinPlugins : Array BuildPlugin := #[
  aliasResolvePlugin,
  envDefinePlugin,
  dataAssetsPlugin,
  cssImportsPlugin,
  tailwindV4Plugin,
  devProxyPlugin,
  bundleManifestPlugin
]

/-! ## 4. `PipelineInstance` Execution Engine -/

structure PipelineInstance where
  config : Config.ResolvedConfig
  plugins : Array BuildPlugin
  timingsRef : IO.Ref (Array PhaseTiming)

namespace PipelineInstance

/-- Construct a `PipelineInstance`, sort built-in + custom + external plugins (`pre` → `normal` → `post`),
    and execute `config` + `configResolved` lifecycle hooks. -/
def create (baseConfig : Config.ResolvedConfig) (extraPlugins : Array BuildPlugin := #[]) :
    IO (Except CliError PipelineInstance) := do
  let t0 ← Ffi.nowMs
  Progress.phaseStart "config"
  let extPlugins := baseConfig.externalPlugins.map PluginHooks.fromExternalSpec
  let ordered := sortPlugins (builtinPlugins ++ extraPlugins ++ extPlugins) baseConfig.command

  let mut curCfg := baseConfig
  for p in ordered do
    if let some cfgHook := p.config then
      match ← cfgHook curCfg with
      | .ok nextCfg => curCfg := nextCfg
      | .error e =>
        let tFail ← Ffi.nowMs
        Progress.phaseEnd "config" false (tFail - t0).toNat
        return .error e

  for p in ordered do
    if let some resolvedHook := p.configResolved then
      resolvedHook curCfg

  let t1 ← Ffi.nowMs
  let cfgMs := (t1 - t0).toNat
  let cfgDetail := s!"{ordered.size} plugins, mode={curCfg.mode}, env={curCfg.env.publicVars.size} public"
  Progress.phaseEnd "config" true cfgMs cfgDetail
  let timingsRef ← IO.mkRef #[{
    phase := "config"
    durationMs := cfgMs
    detail := cfgDetail
  }]
  return .ok { config := curCfg, plugins := ordered, timingsRef }

def recordPhase (inst : PipelineInstance) (phase : String) (durationMs : Nat) (detail : String := "") : IO Unit := do
  inst.timingsRef.modify fun arr => arr.push { phase, durationMs, detail }
  Progress.phaseEnd phase true durationMs detail

def getTimings (inst : PipelineInstance) : IO (Array PhaseTiming) :=
  inst.timingsRef.get

def pluginNames (inst : PipelineInstance) : Array String :=
  inst.plugins.map (·.name)

/-- Execute `resolveId` hooks (first non-`none` result wins). -/
def runResolveId (inst : PipelineInstance) (inp : ResolveIdInput) :
    IO (Except CliError (Option ResolveIdResult)) := do
  for p in inst.plugins do
    if let some h := p.resolveId then
      match ← h inst.config inp with
      | .error e => return .error e
      | .ok (some res) => return .ok (some res)
      | .ok none => continue
  return .ok none

/-- Execute `load` hooks (first non-`none` result wins). -/
def runLoad (inst : PipelineInstance) (idStr : String) :
    IO (Except CliError (Option LoadResult)) := do
  for p in inst.plugins do
    if let some h := p.load then
      match ← h inst.config idStr with
      | .error e => return .error e
      | .ok (some res) => return .ok (some res)
      | .ok none => continue
  return .ok none

/-- Execute `transform` hooks sequentially (`code` piped through every matching plugin). -/
def runTransform (inst : PipelineInstance) (code : String) (idStr : String) :
    IO (Except CliError TransformResult) := do
  let mut cur := code
  let mut lastMap : Option String := none
  for p in inst.plugins do
    if let some h := p.transform then
      match ← h inst.config cur idStr with
      | .error e => return .error e
      | .ok (some res) =>
        cur := res.code
        if res.map.isSome then lastMap := res.map
      | .ok none => continue
  return .ok { code := cur, map := lastMap }

/-- Execute `cssTransform` hooks sequentially (e.g. `@import` bundling → Tailwind v4 → external CSS transforms). -/
def runCssTransform (inst : PipelineInstance) (inp : CssTransformInput) :
    IO (Except CliError CssTransformResult) := do
  let mut curInp := inp
  let mut lastMap : Option String := none
  let mut genBy : Option String := none
  let mut allDeps : Array System.FilePath := #[]
  let mut allWarns : Array String := #[]
  let mut metaOpt : Option Lean.Json := none
  for p in inst.plugins do
    if let some h := p.cssTransform then
      match ← h inst.config curInp with
      | .error e => return .error e
      | .ok (some res) =>
        curInp := { curInp with code := res.code }
        if res.map.isSome then lastMap := res.map
        if res.generatedBy.isSome then genBy := res.generatedBy
        allDeps := allDeps ++ res.dependencies
        allWarns := allWarns ++ res.warnings
        if res.metadata.isSome then metaOpt := res.metadata
      | .ok none => continue
  return .ok {
    code := curInp.code
    map := lastMap
    generatedBy := genBy
    dependencies := allDeps
    warnings := allWarns
    metadata := metaOpt
  }

/-- Execute `configureServer` hooks across all active plugins. -/
def runConfigureServer (inst : PipelineInstance) (srvCtx : ServerHookContext) : IO Unit := do
  for p in inst.plugins do
    if let some h := p.configureServer then
      h srvCtx

/-- Execute `optimizeBundle` hooks (extension point for cache/size/linker optimizer plugins). -/
def runOptimizeBundle (inst : PipelineInstance) (bundle : BundleState) :
    IO (Except CliError BundleState) := do
  let mut cur := bundle
  for p in inst.plugins do
    if let some h := p.optimizeBundle then
      match ← h inst.config cur with
      | .error e => return .error e
      | .ok next => cur := next
  return .ok cur

/-- Execute `generateBundle` hooks sequentially. -/
def runGenerateBundle (inst : PipelineInstance) (bundle : BundleState) :
    IO (Except CliError BundleState) := do
  let mut cur := bundle
  for p in inst.plugins do
    if let some h := p.generateBundle then
      match ← h inst.config cur with
      | .error e => return .error e
      | .ok next => cur := next
  return .ok cur

/-- Execute `writeBundle` hooks sequentially. -/
def runWriteBundle (inst : PipelineInstance) (bundle : BundleState) :
    IO (Except CliError Unit) := do
  for p in inst.plugins do
    if let some h := p.writeBundle then
      match ← h inst.config bundle with
      | .error e => return .error e
      | .ok () => continue
  return .ok ()

/-- Execute `handleHotUpdate` hooks; first plugin returning an `HmrAction` decides the update strategy.
    Falls back cleanly: CSS-only edits → `.cssOnly`; everything else → `.fullRebuild`. -/
def runHandleHotUpdate (inst : PipelineInstance) (ctx : HmrContext) :
    IO (Except CliError HmrAction) := do
  for p in inst.plugins do
    if let some h := p.handleHotUpdate then
      match ← h ctx with
      | .error e => return .error e
      | .ok (some act) => return .ok act
      | .ok none => continue
  if ctx.changedFiles.isEmpty then
    return .ok (.ignore "no files changed")
  let allCss := ctx.changedFiles.all fun p => p.toString.endsWith ".css"
  if allCss && ctx.config.dev.hmrCssOnly then
    return .ok (.cssOnly "CSS-only edit" (ctx.changedFiles.map (·.toString)))
  return .ok (.fullRebuild "source change" (ctx.changedFiles.map (·.toString)))

end PipelineInstance

end LakeportCli.Pipeline
