import Lean.Data.Json
import LakeportCli.Types
import LakeportCli.Config

/-!
# `LakeportCli.PluginHooks` — Vite-Style Pluggable Build & Dev Hook Interface

Defines the ordered, composable build plugin contract shared by built-in Lean plugins
and external executable / JSON-RPC plugins declared in `lakeport.json`:
- `config` / `configResolved`
- `resolveId`
- `load` & `transform`
- `cssTransform`
- `configureServer` (HTTP middleware, proxy rules, HMR broadcast hooks)
- `optimizeBundle` (clean extension slot for cache / size / linker optimizer plugins)
- `generateBundle` / `writeBundle`
- `handleHotUpdate` (targeted CSS-only / custom / full HMR invalidation)
-/

namespace LakeportCli.PluginHooks

inductive PluginEnforce where
  | pre
  | normal
  | post
  deriving Repr, Inhabited, BEq, DecidableEq

inductive PluginApply where
  | both
  | serve
  | build
  deriving Repr, Inhabited, BEq, DecidableEq

def PluginEnforce.ofOption : Option String → PluginEnforce
  | some "pre" => .pre
  | some "post" => .post
  | _ => .normal

def PluginApply.ofOption : Option String → PluginApply
  | some "serve" => .serve
  | some "build" => .build
  | _ => .both

def PluginApply.matchesCommand (a : PluginApply) (cmd : String) : Bool :=
  match a with
  | .both => true
  | .serve => cmd == "serve"
  | .build => cmd != "serve"

/-! ## Hook Input & Output Records -/

structure ResolveIdInput where
  source : String
  importer : Option String := none
  target : String := "web"
  query : Option String := none
  deriving Repr, Inhabited, BEq

structure ResolveIdResult where
  id : String
  external : Bool := false
  virtual : Bool := false
  query : Option String := none
  deriving Repr, Inhabited, BEq

structure LoadResult where
  code : String
  map : Option String := none
  contentType : Option String := none
  deriving Repr, Inhabited, BEq

structure TransformResult where
  code : String
  map : Option String := none
  deriving Repr, Inhabited, BEq

structure CssTransformInput where
  code : String
  id : String
  /-- `"global"` | `"local"` | `"tailwind"` | `"utilities"` -/
  kind : String := "global"
  target : String := "web"
  isRelease : Bool := false
  sourcePath : Option System.FilePath := none
  srcDirs : Array System.FilePath := #[]
  buildDir : System.FilePath := "."
  deriving Inhabited

structure CssTransformResult where
  code : String
  map : Option String := none
  generatedBy : Option String := none
  dependencies : Array System.FilePath := #[]
  warnings : Array String := #[]
  metadata : Option Lean.Json := none
  deriving Inhabited

structure ServerMiddlewareReq where
  method : String
  target : String
  path : String
  headers : Array (String × String) := #[]
  body : String := ""
  deriving Repr, Inhabited

structure ServerMiddlewareResp where
  status : Nat := 200
  contentType : String := "text/plain; charset=utf-8"
  headers : Array (String × String) := #[]
  body : String := ""
  deriving Repr, Inhabited

structure ServerHookContext where
  config : Config.ResolvedConfig
  distDir : System.FilePath
  middlewaresRef : IO.Ref (Array (String × (ServerMiddlewareReq → IO (Option ServerMiddlewareResp))))
  hmrBroadcastHooksRef : IO.Ref (Array (String × (Lean.Json → IO (Option Lean.Json))))
  proxyRulesRef : IO.Ref (Array Config.ProxyRule)

namespace ServerHookContext

def create (config : Config.ResolvedConfig) (distDir : System.FilePath) : IO ServerHookContext := do
  return {
    config
    distDir
    middlewaresRef := ← IO.mkRef #[]
    hmrBroadcastHooksRef := ← IO.mkRef #[]
    proxyRulesRef := ← IO.mkRef config.dev.proxy
  }

def useMiddleware (ctx : ServerHookContext) (name : String)
    (fn : ServerMiddlewareReq → IO (Option ServerMiddlewareResp)) : IO Unit :=
  ctx.middlewaresRef.modify fun arr => arr.push (name, fn)

def useHmrHook (ctx : ServerHookContext) (name : String)
    (fn : Lean.Json → IO (Option Lean.Json)) : IO Unit :=
  ctx.hmrBroadcastHooksRef.modify fun arr => arr.push (name, fn)

def addProxyRule (ctx : ServerHookContext) (rule : Config.ProxyRule) : IO Unit :=
  ctx.proxyRulesRef.modify fun arr => arr.push rule

end ServerHookContext

structure BundleArtifact where
  fileName : String
  /-- `"wasm"` | `"js"` | `"css"` | `"lpcss"` | `"asset"` | `"font"` | `"html"` | `"manifest"` | `"native"` -/
  kind : String
  sha256 : String
  bytes : Nat
  sourcePath : Option String := none
  content : Option String := none
  deriving Repr, Inhabited, BEq

namespace BundleArtifact

def toJson (a : BundleArtifact) : Lean.Json :=
  Lean.Json.mkObj [
    ("fileName", .str a.fileName),
    ("kind", .str a.kind),
    ("sha256", .str a.sha256),
    ("bytes", .num a.bytes),
    ("sourcePath", match a.sourcePath with | some s => .str s | none => .null)
  ]

end BundleArtifact

structure BundleState where
  target : String
  distDir : System.FilePath
  artifacts : Array BundleArtifact := #[]
  metadata : Array (String × Lean.Json) := #[]
  /-- Additional `(relativePath, utf8Content)` files emitted by plugins during `generateBundle`. -/
  extraFiles : Array (String × String) := #[]
  deriving Inhabited

namespace BundleState

def addArtifact (b : BundleState) (a : BundleArtifact) : BundleState :=
  { b with artifacts := b.artifacts.push a }

def emitFile (b : BundleState) (relPath content : String) : BundleState :=
  { b with extraFiles := b.extraFiles.push (relPath, content) }

def setMeta (b : BundleState) (k : String) (v : Lean.Json) : BundleState :=
  let filtered := b.metadata.filter fun (ek, _) => ek != k
  { b with metadata := filtered.push (k, v) }

def toJson (b : BundleState) : Lean.Json :=
  Lean.Json.mkObj [
    ("target", .str b.target),
    ("distDir", .str b.distDir.toString),
    ("artifacts", .arr (b.artifacts.map BundleArtifact.toJson)),
    ("metadata", Lean.Json.mkObj b.metadata.toList),
    ("extraFiles", .arr (b.extraFiles.map fun (p, _) => .str p))
  ]

end BundleState

structure HmrContext where
  changedFiles : Array System.FilePath
  target : String
  distDir : System.FilePath
  config : Config.ResolvedConfig
  previousCssSha : String := ""
  deriving Inhabited

inductive HmrAction where
  | cssOnly (reason : String) (affectedFiles : Array String)
  | fullRebuild (reason : String) (affectedFiles : Array String)
  | customEvent (eventJson : Lean.Json)
  | ignore (reason : String)
  deriving Inhabited

/-! ## Core `BuildPlugin` Interface -/

structure BuildPlugin where
  name : String
  enforce : PluginEnforce := .normal
  apply : PluginApply := .both
  config : Option (Config.ResolvedConfig → IO (Except CliError Config.ResolvedConfig)) := none
  configResolved : Option (Config.ResolvedConfig → IO Unit) := none
  resolveId : Option (Config.ResolvedConfig → ResolveIdInput → IO (Except CliError (Option ResolveIdResult))) := none
  load : Option (Config.ResolvedConfig → String → IO (Except CliError (Option LoadResult))) := none
  transform : Option (Config.ResolvedConfig → String → String → IO (Except CliError (Option TransformResult))) := none
  cssTransform : Option (Config.ResolvedConfig → CssTransformInput → IO (Except CliError (Option CssTransformResult))) := none
  configureServer : Option (ServerHookContext → IO Unit) := none
  /-- Optional bundle optimization hook point (exposed for size/cache/optimizer plugins). -/
  optimizeBundle : Option (Config.ResolvedConfig → BundleState → IO (Except CliError BundleState)) := none
  generateBundle : Option (Config.ResolvedConfig → BundleState → IO (Except CliError BundleState)) := none
  writeBundle : Option (Config.ResolvedConfig → BundleState → IO (Except CliError Unit)) := none
  handleHotUpdate : Option (HmrContext → IO (Except CliError (Option HmrAction))) := none
  deriving Inhabited

/-! ## External Executable / JSON-RPC 2.0 Hook Plugin Adapter -/

private def runExternalRpc (spec : Config.ExternalPluginSpec) (projectRoot : System.FilePath)
    (method : String) (params : Lean.Json) : IO (Except CliError Lean.Json) := do
  let reqObj :=
    if spec.protocol == "stdio-json" then
      Lean.Json.mkObj [
        ("hook", .str method),
        ("plugin", .str spec.name),
        ("options", spec.options),
        ("params", params)
      ]
    else
      Lean.Json.mkObj [
        ("jsonrpc", .str "2.0"),
        ("id", .num 1),
        ("method", .str method),
        ("params", Lean.Json.mkObj [
          ("plugin", .str spec.name),
          ("options", spec.options),
          ("input", params)
        ])
      ]
  let cmdPath :=
    if spec.command.startsWith "./" || spec.command.startsWith "../" then
      (projectRoot / spec.command).toString
    else
      spec.command
  let child ← try
      IO.Process.spawn {
        cmd := cmdPath
        args := spec.args
        cwd := some projectRoot
        stdin := .piped
        stdout := .piped
        stderr := .piped
      }
    catch e =>
      return .error (.toolError s!"external plugin '{spec.name}' failed to spawn ({cmdPath}): {e}")

  let (stdinH, child2) ← child.takeStdin
  stdinH.putStr (reqObj.compress ++ "\n")
  stdinH.flush
  let _ := stdinH

  let stdoutStr ← child2.stdout.readToEnd
  let stderrStr ← child2.stderr.readToEnd
  let code ← child2.wait
  if code != 0 then
    return .error (.buildFailed #[{
      file := "lakeport.json", line := 1, col := 1,
      message := s!"external plugin '{spec.name}' hook '{method}' exited {code}: {strTrim stderrStr}",
      code := "plugin"
    }] s!"plugin:{spec.name}")

  let trimmed := strTrim stdoutStr
  if trimmed.isEmpty then
    return .ok .null

  -- Accept the last non-empty JSON line so plugins may log diagnostic lines earlier if needed
  let lines := (trimmed.splitOn "\n").filter (fun l => !(strTrim l).isEmpty)
  let lastLine := strTrim (lines.getLast?.getD trimmed)
  match Lean.Json.parse lastLine with
  | .error e =>
    return .error (.buildFailed #[{
      file := "lakeport.json", line := 1, col := 1,
      message := s!"external plugin '{spec.name}' hook '{method}' emitted invalid JSON ({e}): {lastLine}",
      code := "plugin"
    }] s!"plugin:{spec.name}")
  | .ok resp =>
    if let .ok errObj := resp.getObjVal? "error" then
      let msg := (errObj.getObjValAs? String "message").toOption.getD errObj.compress
      return .error (.buildFailed #[{
        file := "lakeport.json", line := 1, col := 1,
        message := s!"external plugin '{spec.name}' hook '{method}' error: {msg}",
        code := "plugin"
      }] s!"plugin:{spec.name}")
    match resp.getObjVal? "result" with
    | .ok r => return .ok r
    | .error _ => return .ok resp

private def implementsHook (spec : Config.ExternalPluginSpec) (hookName : String) : Bool :=
  spec.hooks.isEmpty || spec.hooks.contains hookName

private def mergeDefineFromJson (cur : Array (String × String)) (j : Lean.Json) : Array (String × String) := Id.run do
  let mut out := cur
  for (k, v) in jsonObjToArray j do
    let s := match v with
      | .str str => str
      | .bool b => if b then "true" else "false"
      | .num n => n.toString
      | _ => v.compress
    out := out.filter (fun (ek, _) => ek != k)
    out := out.push (k, s)
  return out

/-- Lift an external `ExternalPluginSpec` from `lakeport.json` into a native `BuildPlugin`. -/
def fromExternalSpec (spec : Config.ExternalPluginSpec) : BuildPlugin := {
  name := spec.name
  enforce := PluginEnforce.ofOption spec.enforce
  apply := PluginApply.ofOption spec.apply

  config :=
    if !implementsHook spec "config" then none
    else some fun cfg => do
      let params := Lean.Json.mkObj [("config", cfg.toPublicJson)]
      match ← runExternalRpc spec cfg.root "config" params with
      | .error e => return .error e
      | .ok .null => return .ok cfg
      | .ok res =>
        let mut next := cfg
        if let .ok defObj := res.getObjVal? "define" then
          next := { next with define := mergeDefineFromJson next.define defObj }
        if let .ok aliasObj := res.getObjVal? "alias" then
          next := { next with aliases := mergeDefineFromJson next.aliases aliasObj }
        if let .ok outD := res.getObjValAs? String "outDir" then
          if !outD.isEmpty then next := { next with outDir := outD }
        return .ok next

  configResolved :=
    if !implementsHook spec "configResolved" then none
    else some fun cfg => do
      let params := Lean.Json.mkObj [("config", cfg.toPublicJson)]
      let _ ← runExternalRpc spec cfg.root "configResolved" params
      pure ()

  resolveId :=
    if !implementsHook spec "resolveId" then none
    else some fun cfg inp => do
      let params := Lean.Json.mkObj [
        ("source", .str inp.source),
        ("importer", match inp.importer with | some s => .str s | none => .null),
        ("target", .str inp.target),
        ("query", match inp.query with | some s => .str s | none => .null)
      ]
      match ← runExternalRpc spec cfg.root "resolveId" params with
      | .error e => return .error e
      | .ok .null => return .ok none
      | .ok (.str idStr) => return .ok (some { id := idStr })
      | .ok res =>
        match (res.getObjValAs? String "id").toOption with
        | none => return .ok none
        | some idStr =>
          return .ok (some {
            id := idStr
            external := (res.getObjValAs? Bool "external").toOption.getD false
            virtual := (res.getObjValAs? Bool "virtual").toOption.getD false
            query := (res.getObjValAs? String "query").toOption
          })

  load :=
    if !implementsHook spec "load" then none
    else some fun cfg idStr => do
      let params := Lean.Json.mkObj [("id", .str idStr), ("target", .str cfg.target)]
      match ← runExternalRpc spec cfg.root "load" params with
      | .error e => return .error e
      | .ok .null => return .ok none
      | .ok (.str code) => return .ok (some { code })
      | .ok res =>
        match (res.getObjValAs? String "code").toOption with
        | none => return .ok none
        | some code =>
          return .ok (some {
            code
            map := (res.getObjValAs? String "map").toOption
            contentType := (res.getObjValAs? String "contentType").toOption
          })

  transform :=
    if !implementsHook spec "transform" then none
    else some fun cfg code idStr => do
      let params := Lean.Json.mkObj [
        ("code", .str code),
        ("id", .str idStr),
        ("target", .str cfg.target),
        ("mode", .str cfg.mode)
      ]
      match ← runExternalRpc spec cfg.root "transform" params with
      | .error e => return .error e
      | .ok .null => return .ok none
      | .ok (.str newCode) => return .ok (some { code := newCode })
      | .ok res =>
        match (res.getObjValAs? String "code").toOption with
        | none => return .ok none
        | some newCode =>
          return .ok (some { code := newCode, map := (res.getObjValAs? String "map").toOption })

  cssTransform :=
    if !implementsHook spec "cssTransform" then none
    else some fun cfg inp => do
      let params := Lean.Json.mkObj [
        ("code", .str inp.code),
        ("id", .str inp.id),
        ("kind", .str inp.kind),
        ("target", .str inp.target),
        ("isRelease", .bool inp.isRelease)
      ]
      match ← runExternalRpc spec cfg.root "cssTransform" params with
      | .error e => return .error e
      | .ok .null => return .ok none
      | .ok (.str newCode) => return .ok (some { code := newCode, generatedBy := some spec.name })
      | .ok res =>
        match (res.getObjValAs? String "code").toOption with
        | none => return .ok none
        | some newCode =>
          let warns := (res.getObjValAs? (Array String) "warnings").toOption.getD #[]
          return .ok (some {
            code := newCode
            map := (res.getObjValAs? String "map").toOption
            generatedBy := some spec.name
            warnings := warns
          })

  configureServer :=
    if !implementsHook spec "configureServer" then none
    else some fun srvCtx => do
      srvCtx.useMiddleware s!"external:{spec.name}" fun req => do
        let params := Lean.Json.mkObj [
          ("method", .str req.method),
          ("target", .str req.target),
          ("path", .str req.path),
          ("headers", Lean.Json.mkObj (req.headers.toList.map fun (k, v) => (k, .str v))),
          ("body", .str req.body)
        ]
        match ← runExternalRpc spec srvCtx.config.root "configureServer" params with
        | .error _ => return none
        | .ok .null => return none
        | .ok res =>
          if (res.getObjValAs? Bool "handled").toOption == some false then
            return none
          match (res.getObjValAs? Nat "status").toOption with
          | none => return none
          | some st =>
            let ct := (res.getObjValAs? String "contentType").toOption.getD "text/plain; charset=utf-8"
            let body := (res.getObjValAs? String "body").toOption.getD ""
            return some { status := st, contentType := ct, body }

  generateBundle :=
    if !implementsHook spec "generateBundle" then none
    else some fun cfg bundle => do
      let params := Lean.Json.mkObj [
        ("config", cfg.toPublicJson),
        ("bundle", bundle.toJson)
      ]
      match ← runExternalRpc spec cfg.root "generateBundle" params with
      | .error e => return .error e
      | .ok .null => return .ok bundle
      | .ok res =>
        let mut next := bundle
        if let .ok (.arr extras) := res.getObjVal? "emitFiles" then
          for item in extras do
            if let (some fp, some content) :=
                ((item.getObjValAs? String "fileName").toOption, (item.getObjValAs? String "content").toOption) then
              next := next.emitFile fp content
        if let .ok metaObj := res.getObjVal? "metadata" then
          for (k, v) in jsonObjToArray metaObj do
            next := next.setMeta k v
        return .ok next

  writeBundle :=
    if !implementsHook spec "writeBundle" then none
    else some fun cfg bundle => do
      let params := Lean.Json.mkObj [
        ("config", cfg.toPublicJson),
        ("bundle", bundle.toJson)
      ]
      match ← runExternalRpc spec cfg.root "writeBundle" params with
      | .error e => return .error e
      | .ok _ => return .ok ()

  handleHotUpdate :=
    if !implementsHook spec "handleHotUpdate" then none
    else some fun ctx => do
      let params := Lean.Json.mkObj [
        ("changedFiles", .arr (ctx.changedFiles.map fun p => .str p.toString)),
        ("target", .str ctx.target),
        ("previousCssSha", .str ctx.previousCssSha)
      ]
      match ← runExternalRpc spec ctx.config.root "handleHotUpdate" params with
      | .error e => return .error e
      | .ok .null => return .ok none
      | .ok res =>
        let action := (res.getObjValAs? String "action").toOption.getD ""
        let reason := (res.getObjValAs? String "reason").toOption.getD s!"plugin:{spec.name}"
        let files := ctx.changedFiles.map (·.toString)
        match action with
        | "cssOnly" => return .ok (some (.cssOnly reason files))
        | "fullRebuild" => return .ok (some (.fullRebuild reason files))
        | "ignore" => return .ok (some (.ignore reason))
        | "customEvent" =>
          let ev := (res.getObjVal? "event").toOption.getD (Lean.Json.mkObj [("type", .str "custom")])
          return .ok (some (.customEvent ev))
        | _ => return .ok none
}

end LakeportCli.PluginHooks
