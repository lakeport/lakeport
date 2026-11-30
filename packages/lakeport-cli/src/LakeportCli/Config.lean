import Lean.Data.Json
import LakeportCli.Types
import LakeportCli.Project

/-!
# `LakeportCli.Config` — Unified `lakeport.json` + `lakefile.toml` Build Configuration

Normalizes Vite-inspired project configuration (`lakeport.json` overlaid with `[lakeport]`
from `lakefile.toml`), including:
- `css` & turnkey `tailwind` v4 configuration (`"tailwind": true` or object table)
- `assets` & `publicDir` bundling, content-hashing, font discovery, and inline thresholds
- `resolve.alias` path aliases and compile-time `define` token replacements
- `dev.proxy` reverse-proxy rules (string shorthand or full object table)
- `plugins` external executable / JSON-RPC build hook declarations
- `env` metadata (`LAKEPORT_PUBLIC_*` prefix separation; private vars never serialize to public JSON)
-/

namespace LakeportCli.Config

structure TailwindConfig where
  /-- `none` = auto-detect (`@import "tailwindcss"` in CSS); `some true/false` = explicit override. -/
  enabled : Option Bool := none
  /-- Optional explicit Tailwind CSS input file relative to project root. -/
  input : Option String := none
  /-- Extra source files/globs to scan in addition to automatic `.lp`/`.lean` scanning. -/
  sources : Array String := #[]
  /-- Optional explicit path to `tailwindcss` binary (`@tailwindcss/cli` or standalone). -/
  bin : Option String := none
  /-- Run Tailwind with `--optimize`. Automatically true for `--release` builds. -/
  optimize : Bool := false
  /-- Run Tailwind with `--minify`. -/
  minify : Bool := false
  /-- Emit `.css.map` source map when supported. -/
  sourceMap : Bool := false
  /-- Pinned Tailwind CSS v4 engine version expectation. -/
  version : String := "4.3.5"
  deriving Repr, Inhabited, BEq

structure CssConfig where
  /-- Optional global CSS entry (overrides or supplements `[lakeport].css`). -/
  entry : Option String := none
  /-- Local CSS modules scoping for component stylesheets. -/
  modules : Bool := true
  /-- Inline relative `@import "./..."` files during `cssTransform`. -/
  bundleImports : Bool := true
  /-- Emit CSS source maps where applicable. -/
  sourceMap : Bool := true
  /-- Tailwind CSS v4 configuration. -/
  tailwind : TailwindConfig := {}
  deriving Repr, Inhabited, BEq

structure AssetsConfig where
  /-- Static directory copied verbatim to output root without content hashing (Vite `publicDir`). -/
  publicDir : String := "public"
  /-- Project assets directory bundled, hashed, and staged across all targets. -/
  assetsDir : String := "assets"
  /-- Output subdirectory under `dist/<target>/` for bundled assets. -/
  outAssetsSubdir : String := "assets"
  /-- Content-hash asset filenames (`<stem>-<sha8>.<ext>`) and rewrite CSS `url(...)` references. -/
  hash : Bool := false
  /-- Byte limit for automatic `?inline` / small-asset data URI inlining. -/
  inlineLimit : Nat := 4096
  /-- Optional extra directory to scan for custom fonts (`.woff2`/`.ttf`/`.otf`). -/
  fontsDir : Option String := none
  /-- Emit `asset-manifest.json` into the target output directory. -/
  manifest : Bool := true
  deriving Repr, Inhabited, BEq

structure ProxyRule where
  /-- URL path prefix to match (e.g. `"/api"`). -/
  pathPrefix : String
  /-- Upstream origin URL (e.g. `"http://127.0.0.1:4000"`). -/
  target : String
  /-- Rewrite upstream `Host` header to target authority. -/
  changeOrigin : Bool := true
  /-- Optional prefix replacement (e.g. `some ""` strips `pathPrefix`, `some "/v1"` rewrites it). -/
  rewritePrefix : Option String := none
  /-- Extra request headers forwarded to the upstream server. -/
  headers : Array (String × String) := #[]
  /-- Upstream request timeout in milliseconds. -/
  timeoutMs : UInt32 := 10000
  deriving Repr, Inhabited, BEq

structure DevConfig where
  port : Option Nat := none
  host : Option String := none
  proxy : Array ProxyRule := #[]
  hmrCssOnly : Bool := true
  deriving Repr, Inhabited, BEq

structure ExternalPluginSpec where
  name : String
  command : String
  args : Array String := #[]
  /-- `"json-rpc"` (default JSON-RPC 2.0 over stdin/stdout) or `"stdio-json"`. -/
  protocol : String := "json-rpc"
  /-- `some "pre"` | `none` | `some "post"`. -/
  enforce : Option String := none
  /-- `some "serve"` | `some "build"` | `none` (both). -/
  apply : Option String := none
  /-- Hook names implemented by this plugin (empty = invoke for all standard hooks). -/
  hooks : Array String := #[]
  /-- Arbitrary plugin-specific configuration passed under `params.options`. -/
  options : Lean.Json := Lean.Json.mkObj []
  deriving Inhabited

structure EnvConfig where
  envDir : String := "."
  publicPrefix : String := "LAKEPORT_PUBLIC_"
  mode : String := "development"
  /-- Files loaded in precedence order (`.env`, `.env.local`, `.env.<mode>`, `.env.<mode>.local`). -/
  loadedFiles : Array String := #[]
  /-- All loaded env variables (internal build-time only; NEVER emitted to client bundles). -/
  loaded : Array (String × String) := #[]
  /-- Strictly filtered `LAKEPORT_PUBLIC_*` variables safe for compile-time & client injection. -/
  publicVars : Array (String × String) := #[]
  deriving Repr, Inhabited, BEq

structure AndroidSigningConfig where
  keystorePath : Option String := none
  keyAlias : Option String := none
  storePasswordEnv : Option String := none
  keyPasswordEnv : Option String := none
  deriving Repr, Inhabited, BEq

structure AppleSigningConfig where
  signingIdentity : Option String := none
  provisioningProfile : Option String := none
  teamId : Option String := none
  deriving Repr, Inhabited, BEq

structure DesktopSigningConfig where
  linuxSigner : Option String := none
  windowsCertificate : Option String := none
  windowsCertPasswordEnv : Option String := none
  deriving Repr, Inhabited, BEq

structure DistributionConfig where
  android : AndroidSigningConfig := {}
  ios : AppleSigningConfig := {}
  macos : AppleSigningConfig := {}
  desktop : DesktopSigningConfig := {}
  deriving Repr, Inhabited, BEq

structure ResolvedConfig where
  root : System.FilePath
  /-- `"build"` | `"serve"` | `"check"`. -/
  command : String := "build"
  /-- `"development"` | `"production"` (or custom `--mode`). -/
  mode : String := "development"
  /-- Active target (`web`, `android`, `ios`, `macos`, `linux`, `windows`). -/
  target : String := "web"
  release : Bool := false
  /-- Verified production distribution build intent (`--distribute`, distinct from local `--release` optimization). -/
  distribute : Bool := false
  distribution : DistributionConfig := {}
  outDir : String := "dist"
  targets : Array String := Project.allBuildTargets
  aliases : Array (String × String) := #[]
  define : Array (String × String) := #[]
  css : CssConfig := {}
  assets : AssetsConfig := {}
  dev : DevConfig := {}
  env : EnvConfig := {}
  externalPlugins : Array ExternalPluginSpec := #[]
  configPath : Option System.FilePath := none
  rawJson : Lean.Json := Lean.Json.mkObj []
  deriving Inhabited

/-! ## JSON Parsing Helpers -/

private def getField? (j : Lean.Json) (k : String) : Option Lean.Json :=
  match j with
  | .obj _ => (j.getObjVal? k).toOption
  | _ => none

private def expectStr (ctx : String) (j : Lean.Json) : Except CliError String :=
  match j with
  | .str s => .ok s
  | _ => .error (.projectError s!"{ctx}: expected string")

private def expectBool (ctx : String) (j : Lean.Json) : Except CliError Bool :=
  match j with
  | .bool b => .ok b
  | _ => .error (.projectError s!"{ctx}: expected boolean")

private def expectNat (ctx : String) (j : Lean.Json) : Except CliError Nat :=
  match j.getNat? with
  | .ok n => .ok n
  | .error _ => .error (.projectError s!"{ctx}: expected non-negative integer")

private def expectObj (ctx : String) (j : Lean.Json) : Except CliError Lean.Json :=
  match j with
  | .obj _ => .ok j
  | _ => .error (.projectError s!"{ctx}: expected JSON object")

private def getOptStr (ctx : String) (j : Lean.Json) (k : String) : Except CliError (Option String) :=
  match getField? j k with
  | none => .ok none
  | some .null => .ok none
  | some v => some <$> expectStr s!"{ctx}.{k}" v

private def getOptBool (ctx : String) (j : Lean.Json) (k : String) : Except CliError (Option Bool) :=
  match getField? j k with
  | none => .ok none
  | some .null => .ok none
  | some v => some <$> expectBool s!"{ctx}.{k}" v

private def getOptNat (ctx : String) (j : Lean.Json) (k : String) : Except CliError (Option Nat) :=
  match getField? j k with
  | none => .ok none
  | some .null => .ok none
  | some v => some <$> expectNat s!"{ctx}.{k}" v

private def getStrArray (ctx : String) (j : Lean.Json) (k : String) : Except CliError (Array String) := do
  match getField? j k with
  | none => return #[]
  | some (.arr xs) =>
    let mut out : Array String := #[]
    for x in xs do
      out := out.push (← expectStr s!"{ctx}.{k}[]" x)
    return out
  | some _ => throw (.projectError s!"{ctx}.{k}: expected array of strings")

private def getStrPairs (ctx : String) (j : Lean.Json) : Except CliError (Array (String × String)) := do
  let _ ← expectObj ctx j
  let mut out : Array (String × String) := #[]
  for (k, v) in jsonObjToArray j do
    let s ← match v with
      | .str s => pure s
      | .bool b => pure (if b then "true" else "false")
      | .num n => pure n.toString
      | _ => throw (.projectError s!"{ctx}.{k}: expected string, number, or boolean")
    out := out.push (k, s)
  return out

private def parseTailwindJson (ctx : String) (j : Lean.Json) (base : TailwindConfig := {}) :
    Except CliError TailwindConfig := do
  match j with
  | .bool b => return { base with enabled := some b }
  | .obj _ =>
    let enabled ← match ← getOptBool ctx j "enabled" with
      | some b => pure (some b)
      | none => pure base.enabled
    let input := (← getOptStr ctx j "input").orElse (fun _ => base.input)
    let sources ← match getField? j "sources" with
      | some _ => getStrArray ctx j "sources"
      | none => pure base.sources
    let bin := (← getOptStr ctx j "bin").orElse (fun _ => base.bin)
    let optimize := (← getOptBool ctx j "optimize").getD base.optimize
    let minify := (← getOptBool ctx j "minify").getD base.minify
    let sourceMap := (← getOptBool ctx j "sourceMap").getD base.sourceMap
    let version := (← getOptStr ctx j "version").getD base.version
    return { enabled, input, sources, bin, optimize, minify, sourceMap, version }
  | _ => throw (.projectError s!"{ctx}: expected boolean or object")

private def parseCssJson (ctx : String) (j : Lean.Json) (base : CssConfig := {}) :
    Except CliError CssConfig := do
  let _ ← expectObj ctx j
  let entry := (← getOptStr ctx j "entry").orElse (fun _ => base.entry)
  let modules := (← getOptBool ctx j "modules").getD base.modules
  let bundleImports := (← getOptBool ctx j "bundleImports").getD base.bundleImports
  let sourceMap := (← getOptBool ctx j "sourceMap").getD base.sourceMap
  let tailwind ← match getField? j "tailwind" with
    | some tw => parseTailwindJson s!"{ctx}.tailwind" tw base.tailwind
    | none => pure base.tailwind
  return { entry, modules, bundleImports, sourceMap, tailwind }

private def parseAssetsJson (ctx : String) (j : Lean.Json) (base : AssetsConfig := {}) :
    Except CliError AssetsConfig := do
  let _ ← expectObj ctx j
  let publicDir := (← getOptStr ctx j "publicDir").getD base.publicDir
  let assetsDir := (← getOptStr ctx j "assetsDir").getD base.assetsDir
  let outAssetsSubdir := (← getOptStr ctx j "outAssetsSubdir").getD base.outAssetsSubdir
  let hash := (← getOptBool ctx j "hash").getD base.hash
  let inlineLimit := (← getOptNat ctx j "inlineLimit").getD base.inlineLimit
  let fontsDir := (← getOptStr ctx j "fontsDir").orElse (fun _ => base.fontsDir)
  let manifest := (← getOptBool ctx j "manifest").getD base.manifest
  return { publicDir, assetsDir, outAssetsSubdir, hash, inlineLimit, fontsDir, manifest }

private def parseProxyRules (ctx : String) (j : Lean.Json) : Except CliError (Array ProxyRule) := do
  let _ ← expectObj ctx j
  let mut rules : Array ProxyRule := #[]
  for (pfx, v) in jsonObjToArray j do
    if pfx.isEmpty || !pfx.startsWith "/" then
      throw (.projectError s!"{ctx}: proxy prefix '{pfx}' must start with '/'")
    match v with
    | .str targetUrl =>
      rules := rules.push { pathPrefix := pfx, target := targetUrl }
    | .obj _ =>
      let some targetUrl ← getOptStr s!"{ctx}.{pfx}" v "target"
        | throw (.projectError s!"{ctx}.{pfx}: missing required string field 'target'")
      let changeOrigin := (← getOptBool s!"{ctx}.{pfx}" v "changeOrigin").getD true
      let rw1 ← getOptStr s!"{ctx}.{pfx}" v "rewrite"
      let rw2 ← getOptStr s!"{ctx}.{pfx}" v "rewritePrefix"
      let rewritePrefix := rw1.orElse fun _ => rw2
      let headers ← match getField? v "headers" with
        | some hj => getStrPairs s!"{ctx}.{pfx}.headers" hj
        | none => pure #[]
      let timeoutMsNat := (← getOptNat s!"{ctx}.{pfx}" v "timeoutMs").getD 10000
      rules := rules.push {
        pathPrefix := pfx
        target := targetUrl
        changeOrigin
        rewritePrefix
        headers
        timeoutMs := UInt32.ofNat (if timeoutMsNat == 0 then 10000 else timeoutMsNat)
      }
    | _ => throw (.projectError s!"{ctx}.{pfx}: expected target URL string or proxy config object")
  return rules

private def parseDevJson (ctx : String) (j : Lean.Json) (base : DevConfig := {}) :
    Except CliError DevConfig := do
  let _ ← expectObj ctx j
  let port := (← getOptNat ctx j "port").orElse (fun _ => base.port)
  if let some p := port then
    if p > 65535 then
      throw (.projectError s!"{ctx}.port: must be in 0..65535 (got {p})")
  let host := (← getOptStr ctx j "host").orElse (fun _ => base.host)
  let proxy ← match getField? j "proxy" with
    | some pj => parseProxyRules s!"{ctx}.proxy" pj
    | none => pure base.proxy
  let hmrCssOnly := (← getOptBool ctx j "hmrCssOnly").getD base.hmrCssOnly
  return { port, host, proxy, hmrCssOnly }

private def parseExternalPlugin (ctx : String) (j : Lean.Json) : Except CliError ExternalPluginSpec := do
  let _ ← expectObj ctx j
  let some name ← getOptStr ctx j "name"
    | throw (.projectError s!"{ctx}: missing required string field 'name'")
  if name.isEmpty then
    throw (.projectError s!"{ctx}.name: must not be empty")
  let (command, cmdExtraArgs) ← match getField? j "command" with
    | some (.str c) =>
      if c.isEmpty then throw (.projectError s!"{ctx} ({name}).command: must not be empty")
      pure (c, #[])
    | some (.arr xs) =>
      if xs.isEmpty then throw (.projectError s!"{ctx} ({name}).command: array must not be empty")
      let mut strs : Array String := #[]
      for item in xs do
        match item with
        | .str s => strs := strs.push s
        | _ => throw (.projectError s!"{ctx} ({name}).command: expected array of strings")
      if strs[0]!.isEmpty then throw (.projectError s!"{ctx} ({name}).command[0]: must not be empty")
      pure (strs[0]!, strs.extract 1 strs.size)
    | _ => throw (.projectError s!"{ctx} ({name}): missing required 'command' (string or string array)")
  let extraArgs ← getStrArray ctx j "args"
  let args := cmdExtraArgs ++ extraArgs
  let protocol := (← getOptStr ctx j "protocol").getD "json-rpc"
  if protocol != "json-rpc" && protocol != "stdio-json" then
    throw (.projectError s!"{ctx} ({name}).protocol: expected 'json-rpc' or 'stdio-json' (got '{protocol}')")
  let enforce ← getOptStr ctx j "enforce"
  if let some e := enforce then
    if e != "pre" && e != "post" then
      throw (.projectError s!"{ctx} ({name}).enforce: expected 'pre' or 'post' (got '{e}')")
  let apply ← getOptStr ctx j "apply"
  if let some a := apply then
    if a != "serve" && a != "build" then
      throw (.projectError s!"{ctx} ({name}).apply: expected 'serve' or 'build' (got '{a}')")
  let hooks ← getStrArray ctx j "hooks"
  let options := (getField? j "options").getD (Lean.Json.mkObj [])
  return { name, command, args, protocol, enforce, apply, hooks, options }

private def parsePluginsArray (ctx : String) (j : Lean.Json) : Except CliError (Array ExternalPluginSpec) := do
  match j with
  | .arr xs =>
    let mut out : Array ExternalPluginSpec := #[]
    for idx in [0:xs.size] do
      out := out.push (← parseExternalPlugin s!"{ctx}[{idx}]" xs[idx]!)
    return out
  | _ => throw (.projectError s!"{ctx}: expected array of plugin objects")

private def parseDistributionJson (ctx : String) (j : Lean.Json) : Except CliError DistributionConfig := do
  let _ ← expectObj ctx j
  let android ← match getField? j "android" with
    | none => pure ({} : AndroidSigningConfig)
    | some aj =>
      let _ ← expectObj s!"{ctx}.android" aj
      let keystorePath ← getOptStr s!"{ctx}.android" aj "keystorePath"
      let keyAlias ← getOptStr s!"{ctx}.android" aj "keyAlias"
      let storePasswordEnv ← getOptStr s!"{ctx}.android" aj "storePasswordEnv"
      let keyPasswordEnv ← getOptStr s!"{ctx}.android" aj "keyPasswordEnv"
      pure ({ keystorePath, keyAlias, storePasswordEnv, keyPasswordEnv } : AndroidSigningConfig)
  let ios ← match getField? j "ios" with
    | none => pure ({} : AppleSigningConfig)
    | some ij =>
      let _ ← expectObj s!"{ctx}.ios" ij
      let signingIdentity ← getOptStr s!"{ctx}.ios" ij "signingIdentity"
      let provisioningProfile ← getOptStr s!"{ctx}.ios" ij "provisioningProfile"
      let teamId ← getOptStr s!"{ctx}.ios" ij "teamId"
      pure ({ signingIdentity, provisioningProfile, teamId } : AppleSigningConfig)
  let macos ← match getField? j "macos" with
    | none => pure ({} : AppleSigningConfig)
    | some mj =>
      let _ ← expectObj s!"{ctx}.macos" mj
      let signingIdentity ← getOptStr s!"{ctx}.macos" mj "signingIdentity"
      let provisioningProfile ← getOptStr s!"{ctx}.macos" mj "provisioningProfile"
      let teamId ← getOptStr s!"{ctx}.macos" mj "teamId"
      pure ({ signingIdentity, provisioningProfile, teamId } : AppleSigningConfig)
  let desktop ← match getField? j "desktop" with
    | none => pure ({} : DesktopSigningConfig)
    | some dj =>
      let _ ← expectObj s!"{ctx}.desktop" dj
      let linuxSigner ← getOptStr s!"{ctx}.desktop" dj "linuxSigner"
      let windowsCertificate ← getOptStr s!"{ctx}.desktop" dj "windowsCertificate"
      let windowsCertPasswordEnv ← getOptStr s!"{ctx}.desktop" dj "windowsCertPasswordEnv"
      pure ({ linuxSigner, windowsCertificate, windowsCertPasswordEnv } : DesktopSigningConfig)
  return { android, ios, macos, desktop }

/-- Parse a `lakeport.json` document into a `ResolvedConfig` layered atop defaults from `app`. -/
def parseLakeportJson (cfgPath : System.FilePath) (j : Lean.Json)
    (app : Package) (command : String) (target : String) (release : Bool)
    (modeOverride : Option String := none) (distribute : Bool := false) : Except CliError ResolvedConfig := do
  let ctx := cfgPath.toString
  let _ ← expectObj ctx j
  let effRelease := release || distribute
  let defaultMode := match modeOverride with
    | some m => m
    | none => if command == "serve" then "development" else if effRelease then "production" else "development"
  let outDir := (← getOptStr ctx j "outDir").getD app.lakeport.outDir
  let targets ← match getField? j "targets" with
    | some _ =>
      let ts ← getStrArray ctx j "targets"
      for t in ts do
        if !Project.allBuildTargets.contains t then
          throw (.projectError s!"{ctx}.targets: unsupported target '{t}'")
      pure (if ts.isEmpty then Project.allBuildTargets else ts)
    | none => pure Project.allBuildTargets

  let mut aliases : Array (String × String) := #[]
  if let some resObj := getField? j "resolve" then
    let _ ← expectObj s!"{ctx}.resolve" resObj
    if let some alObj := getField? resObj "alias" then
      aliases := aliases ++ (← getStrPairs s!"{ctx}.resolve.alias" alObj)
  if let some alObj := getField? j "alias" then
    aliases := aliases ++ (← getStrPairs s!"{ctx}.alias" alObj)

  let define ← match getField? j "define" with
    | some dj => getStrPairs s!"{ctx}.define" dj
    | none => pure #[]

  let mut css : CssConfig := { entry := app.lakeport.css }
  if let some cssVal := getField? j "css" then
    match cssVal with
    | .str s => css := { css with entry := some s }
    | .obj _ => css ← parseCssJson s!"{ctx}.css" cssVal css
    | _ => throw (.projectError s!"{ctx}.css: expected string or object")
  if let some twVal := getField? j "tailwind" then
    let tw ← parseTailwindJson s!"{ctx}.tailwind" twVal css.tailwind
    css := { css with tailwind := tw }
  if effRelease then
    css := { css with tailwind := { css.tailwind with optimize := true } }

  let mut assets : AssetsConfig := { hash := effRelease }
  if let some pubDir ← getOptStr ctx j "publicDir" then
    assets := { assets with publicDir := pubDir }
  if let some aj := getField? j "assets" then
    assets ← parseAssetsJson s!"{ctx}.assets" aj assets

  let dev ← match getField? j "dev" with
    | some dj => parseDevJson s!"{ctx}.dev" dj {}
    | none => pure {}

  let mut env : EnvConfig := { mode := defaultMode }
  if let some ep ← getOptStr ctx j "envPrefix" then
    env := { env with publicPrefix := ep }
  if let some ed ← getOptStr ctx j "envDir" then
    env := { env with envDir := ed }
  if let some ej := getField? j "env" then
    let _ ← expectObj s!"{ctx}.env" ej
    if let some ed ← getOptStr s!"{ctx}.env" ej "dir" then
      env := { env with envDir := ed }
    if let some ep ← getOptStr s!"{ctx}.env" ej "publicPrefix" then
      env := { env with publicPrefix := ep }

  let externalPlugins ← match getField? j "plugins" with
    | some pj => parsePluginsArray s!"{ctx}.plugins" pj
    | none => pure #[]

  let distribution ← match getField? j "distribution" with
    | some dj => parseDistributionJson s!"{ctx}.distribution" dj
    | none => pure {}

  return {
    root := app.root
    command
    mode := env.mode
    target
    release := effRelease
    distribute
    distribution
    outDir
    targets
    aliases
    define
    css
    assets
    dev
    env
    externalPlugins
    configPath := some cfgPath
    rawJson := j
  }

/-- Load `lakeport.json` from `app.root` if present, otherwise derive defaults from `app` (`lakefile.toml`). -/
def loadResolvedConfig (app : Package) (command : String := "build")
    (target : String := "web") (release : Bool := false)
    (modeOverride : Option String := none) (distribute : Bool := false) : IO (Except CliError ResolvedConfig) := do
  let effRelease := release || distribute
  let envModeOpt ← IO.getEnv "LAKEPORT_MODE"
  let effMode := modeOverride.orElse (fun _ => envModeOpt.filter (fun s => !(strTrim s).isEmpty))
  let cfgPath := app.root / "lakeport.json"
  if ← cfgPath.pathExists then
    let raw ← IO.FS.readFile cfgPath
    match Lean.Json.parse raw with
    | .error e => return .error (.projectError s!"{cfgPath}: invalid JSON: {e}")
    | .ok j => return parseLakeportJson cfgPath j app command target effRelease effMode distribute
  else
    let defaultMode := match effMode with
      | some m => m
      | none => if command == "serve" then "development" else if effRelease then "production" else "development"
    return .ok {
      root := app.root
      command
      mode := defaultMode
      target
      release := effRelease
      distribute
      outDir := app.lakeport.outDir
      css := {
        entry := app.lakeport.css
        tailwind := { optimize := effRelease }
      }
      assets := { hash := effRelease }
      env := { mode := defaultMode }
      configPath := none
    }

/-- Resolve a path alias from `cfg.aliases` against `spec` (longest matching prefix wins). -/
def applyAliases (aliases : Array (String × String)) (root : System.FilePath) (spec : String) : Option String := Id.run do
  let mut best : Option (String × String) := none
  for (find, repl) in aliases do
    let matchesExact := spec == find
    let matchesSlash := if find.endsWith "/" then spec.startsWith find else spec.startsWith (find ++ "/")
    if matchesExact || matchesSlash then
      match best with
      | none => best := some (find, repl)
      | some (prevFind, _) =>
        if find.length > prevFind.length then
          best := some (find, repl)
  match best with
  | none => none
  | some (find, repl) =>
    let rest := strDrop spec find.length
    let base := if repl.startsWith "/" then repl else (root / repl).toString
    some (base ++ rest)

/-- Public-safe JSON summary of `ResolvedConfig` (NEVER includes private env vars). -/
def ResolvedConfig.toPublicJson (c : ResolvedConfig) : Lean.Json :=
  let aliasJson := Lean.Json.mkObj (c.aliases.toList.map fun (k, v) => (k, .str v))
  let defineJson := Lean.Json.mkObj (c.define.toList.map fun (k, v) => (k, .str v))
  let pubEnvJson := Lean.Json.mkObj (c.env.publicVars.toList.map fun (k, v) => (k, .str v))
  let proxyJson := c.dev.proxy.map fun r =>
    Lean.Json.mkObj [
      ("prefix", .str r.pathPrefix),
      ("target", .str r.target),
      ("changeOrigin", .bool r.changeOrigin),
      ("rewrite", match r.rewritePrefix with | some s => .str s | none => .null)
    ]
  Lean.Json.mkObj [
    ("root", .str c.root.toString),
    ("command", .str c.command),
    ("mode", .str c.mode),
    ("target", .str c.target),
    ("release", .bool c.release),
    ("distribute", .bool c.distribute),
    ("outDir", .str c.outDir),
    ("targets", .arr (c.targets.map .str)),
    ("configPath", match c.configPath with | some p => .str p.toString | none => .null),
    ("aliases", aliasJson),
    ("define", defineJson),
    ("tailwind", Lean.Json.mkObj [
      ("enabled", match c.css.tailwind.enabled with | some b => .bool b | none => .str "auto"),
      ("input", match c.css.tailwind.input with | some s => .str s | none => .null),
      ("optimize", .bool c.css.tailwind.optimize),
      ("minify", .bool c.css.tailwind.minify),
      ("version", .str c.css.tailwind.version)
    ]),
    ("assets", Lean.Json.mkObj [
      ("publicDir", .str c.assets.publicDir),
      ("assetsDir", .str c.assets.assetsDir),
      ("hash", .bool c.assets.hash),
      ("inlineLimit", .num c.assets.inlineLimit),
      ("manifest", .bool c.assets.manifest)
    ]),
    ("dev", Lean.Json.mkObj [
      ("hmrCssOnly", .bool c.dev.hmrCssOnly),
      ("proxy", .arr proxyJson)
    ]),
    ("env", Lean.Json.mkObj [
      ("mode", .str c.env.mode),
      ("publicPrefix", .str c.env.publicPrefix),
      ("loadedFiles", .arr (c.env.loadedFiles.map .str)),
      ("publicVars", pubEnvJson)
    ]),
    ("externalPlugins", .arr (c.externalPlugins.map fun p => .str p.name))
  ]

end LakeportCli.Config
