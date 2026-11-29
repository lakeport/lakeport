import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Project
import LakeportCli.Config
import LakeportCli.Assets
import LakeportCli.Tailwind
import LakeportCli.PluginHooks
import LakeportCli.Progress
import LakeportCli.Pipeline
import LakeportCli.LpCss
import LakeportCli.Build

/-!
# `LakeportCli.TestPipeline` — Vite-Style Pipeline, Turnkey Tailwind CSS v4, Assets, `.env`, Proxy & HMR Tests
-/

namespace LakeportCli.TestPipeline

private def assertCond (cond : Bool) (msg : String) : IO Unit := do
  if !cond then
    throw <| IO.userError s!"ASSERTION FAILED: {msg}"

private def assertEq [BEq α] [Repr α] (got want : α) (label : String := "") : IO Unit := do
  if !(got == want) then
    throw <| IO.userError s!"ASSERT_EQ FAILED ({label}):\n  got:  {reprStr got}\n  want: {reprStr want}"

private def containsSub (s sub : String) : Bool :=
  (s.splitOn sub).length > 1

private partial def rmTree (p : System.FilePath) : IO Unit := do
  if ← p.pathExists then
    if ← Ffi.isSymlink p.toString then
      IO.FS.removeFile p
    else if ← p.isDir then
      for e in (← p.readDir) do
        rmTree e.path
      IO.FS.removeDir p
    else
      IO.FS.removeFile p

/-! ## 1. Unit & Offline Integration Tests -/

private def testEnvAndConfigIsolation (workRoot : System.FilePath) : IO Unit := do
  let dir := workRoot / "env-config-unit"
  rmTree dir
  IO.FS.createDirAll (dir / "src")
  IO.FS.writeFile (dir / "lakefile.toml")
    "name = \"envdemo\"\n\n[lakeport]\nentry = \"App\"\n"
  IO.FS.writeFile (dir / "lakeport.json") (
    "{\n" ++
    "  \"define\": { \"__APP_VER__\": \"\\\"1.2.3\\\"\" },\n" ++
    "  \"alias\": { \"@/\": \"src/\", \"@components\": \"src/Components\" },\n" ++
    "  \"css\": { \"bundleImports\": true, \"tailwind\": { \"enabled\": true } },\n" ++
    "  \"assets\": { \"hash\": true, \"publicDir\": \"public\", \"assetsDir\": \"assets\" },\n" ++
    "  \"dev\": { \"proxy\": { \"/api\": { \"target\": \"http://127.0.0.1:4000\", \"rewritePrefix\": \"/v1\" } } }\n" ++
    "}\n"
  )
  IO.FS.writeFile (dir / ".env")
    "LAKEPORT_PUBLIC_API=https://base.example\nLAKEPORT_PUBLIC_TITLE=\"Base Title\"\nDATABASE_URL=postgres://secret-base\n"
  IO.FS.writeFile (dir / ".env.local")
    "LAKEPORT_PUBLIC_TITLE=\"Local Override\"\nAPI_SECRET=super-secret-local-token\n"
  IO.FS.writeFile (dir / ".env.production")
    "LAKEPORT_PUBLIC_API=https://prod.example\nPRIVATE_KEY=prod-private-key\n"
  IO.FS.writeFile (dir / ".env.production.local")
    "LAKEPORT_PUBLIC_FLAG=enabled\n"

  let pkg ← match ← Project.loadPackage dir with
    | .ok p => pure p
    | .error e => throw <| IO.userError s!"loadPackage failed: {e}"
  let cfg0 ← match ← Config.loadResolvedConfig pkg "build" "web" true with
    | .ok c => pure c
    | .error e => throw <| IO.userError s!"loadResolvedConfig failed: {e}"
  let pipe ← match ← Pipeline.PipelineInstance.create cfg0 with
    | .ok p => pure p
    | .error e => throw <| IO.userError s!"PipelineInstance.create failed: {e}"
  let cfg := pipe.config

  assertEq cfg.mode "production" "release mode"
  assertEq cfg.assets.hash true "assets.hash"
  assertEq cfg.css.tailwind.enabled (some true) "tailwind enabled"
  assertEq cfg.dev.proxy.size 1 "proxy rules parsed"
  assertEq cfg.dev.proxy[0]!.pathPrefix "/api" "proxy prefix"
  assertEq cfg.dev.proxy[0]!.rewritePrefix (some "/v1") "proxy rewritePrefix"

  let pubLookup (k : String) : Option String :=
    (cfg.env.publicVars.find? (·.1 == k)).map (·.2)
  assertEq (pubLookup "LAKEPORT_PUBLIC_API") (some "https://prod.example") ".env.production overrides .env"
  assertEq (pubLookup "LAKEPORT_PUBLIC_TITLE") (some "Local Override") ".env.local overrides .env"
  assertEq (pubLookup "LAKEPORT_PUBLIC_FLAG") (some "enabled") ".env.production.local loaded"
  -- Strict public/private isolation: secrets MUST NEVER appear in publicVars or public JSON
  assertEq (pubLookup "DATABASE_URL") none "DATABASE_URL must not be public"
  assertEq (pubLookup "API_SECRET") none "API_SECRET must not be public"
  assertEq (pubLookup "PRIVATE_KEY") none "PRIVATE_KEY must not be public"
  let pubJsonText := cfg.toPublicJson.compress
  assertCond (!containsSub pubJsonText "secret-base") "public JSON must never leak DATABASE_URL"
  assertCond (!containsSub pubJsonText "super-secret-local-token") "public JSON must never leak API_SECRET"
  assertCond (!containsSub pubJsonText "prod-private-key") "public JSON must never leak PRIVATE_KEY"
  assertCond (containsSub pubJsonText "https://prod.example") "public JSON includes public env"

  -- Alias resolution
  assertEq (Config.applyAliases cfg.aliases cfg.root "@/App.lp") (some ((cfg.root / "src/").toString ++ "App.lp")) "@/ prefix alias"
  assertEq (Config.applyAliases cfg.aliases cfg.root "@components/Card.lp") (some ((cfg.root / "src/Components").toString ++ "/Card.lp")) "segment alias"
  assertEq (Config.applyAliases cfg.aliases cfg.root "@componentsExtra/Card.lp") none "segment alias does not match partial prefix"

private def testAssetsFontsAndQueries (workRoot : System.FilePath) : IO Unit := do
  -- Base64 & Data URI
  assertEq (Assets.base64Encode "hello".toUTF8) "aGVsbG8=" "base64 hello"
  assertEq (Assets.base64Encode "Man".toUTF8) "TWFu" "base64 Man"
  assertEq (Assets.base64Encode "M".toUTF8) "TQ==" "base64 M"
  assertEq (Assets.encodeDataUri "icon.svg" "<svg/>".toUTF8) "data:image/svg+xml;base64,PHN2Zy8+" "data URI"

  -- Font inference & @font-face generation
  assertEq (Assets.inferFontMetadata "Inter-BoldItalic.woff2") ("Inter", "700", "italic") "Inter BoldItalic"
  assertEq (Assets.inferFontMetadata "Geist-Variable.woff2") ("Geist", "100 900", "normal") "Geist Variable"
  assertEq (Assets.inferFontMetadata "JetBrainsMono-Medium.ttf") ("JetBrainsMono", "500", "normal") "JetBrainsMono Medium"

  let dir := workRoot / "assets-unit"
  let dist := dir / "dist"
  let nat := dir / "native"
  rmTree dir
  IO.FS.createDirAll (dir / "assets/fonts")
  IO.FS.createDirAll (dir / "public")
  IO.FS.writeFile (dir / "assets/logo.svg") "<svg viewBox=\"0 0 10 10\"><circle cx=\"5\" cy=\"5\" r=\"4\"/></svg>"
  IO.FS.writeBinFile (dir / "assets/fonts/BrandSans-Bold.woff2") "wOF2-fake-font-bytes".toUTF8
  IO.FS.writeFile (dir / "public/robots.txt") "User-agent: *\nAllow: /\n"

  let assetCfg : Config.AssetsConfig := { hash := true, inlineLimit := 4096 }
  let staged ← Assets.stageProjectAssets dir assetCfg dist "web" (some nat)
  assertCond (staged.assets.any fun a => a.sourceRel == "assets/logo.svg" && a.hashed && containsSub a.outputRel "logo-") "hashed logo.svg"
  assertCond (staged.fonts.any fun f => f.family == "BrandSans" && f.weight == "700" && f.format == "woff2") "discovered BrandSans font"
  assertCond (staged.publicFiles.any fun p => p.outputRel == "robots.txt" && !p.hashed) "verbatim public/robots.txt"
  assertCond (← (dist / "robots.txt").pathExists) "dist/robots.txt exists"
  assertCond (← (dist / "asset-manifest.json").pathExists) "asset-manifest.json written"
  assertCond (← (nat / "assets/logo.svg").pathExists) "native logical asset path staged"

  -- CSS url() rewriting
  let rawCss := ".hero { background: url(\"/assets/logo.svg\"); mask: url('./assets/logo.svg'); }"
  let rewritten := Assets.rewriteCssAssetUrls rawCss staged.urlMap
  assertCond (!containsSub rewritten "\"/assets/logo.svg\"") "rewrote quoted /assets/logo.svg"
  assertCond (!containsSub rewritten "'./assets/logo.svg'") "rewrote single-quoted ./assets/logo.svg"
  assertCond (containsSub rewritten "/assets/logo-") "contains hashed logo URL"

  -- @font-face deduplication
  let ff1 := Assets.generateFontFaceCss staged.fonts ""
  assertCond (containsSub ff1 "font-family: \"BrandSans\"") "generated BrandSans @font-face"
  let ff2 := Assets.generateFontFaceCss staged.fonts ff1
  assertCond (!containsSub ff2 "BrandSans") "did not duplicate existing BrandSans @font-face"

  -- Asset queries (?url, ?raw, ?inline)
  assertEq (Assets.splitAssetQuery "assets/logo.svg?inline") ("assets/logo.svg", some "inline") "split query"
  let qRaw ← match ← Assets.loadAssetWithQuery dir assetCfg (dir / "assets/logo.svg") "raw" with
    | .ok v => pure v
    | .error e => throw <| IO.userError s!"?raw failed: {e}"
  assertCond (containsSub qRaw.1 "<svg") "?raw loads raw SVG text"
  let qInline ← match ← Assets.loadAssetWithQuery dir assetCfg (dir / "assets/logo.svg") "inline" with
    | .ok v => pure v
    | .error e => throw <| IO.userError s!"?inline failed: {e}"
  assertCond (qInline.1.startsWith "data:image/svg+xml;base64,") "?inline loads base64 data URI"
  let qUrl ← match ← Assets.loadAssetWithQuery dir assetCfg (dir / "assets/logo.svg") "url" with
    | .ok v => pure v
    | .error e => throw <| IO.userError s!"?url failed: {e}"
  assertCond (qUrl.1.startsWith "/assets/logo-") "?url returns hashed URL"

private def testPluginOrderingHooksAndExternalRpc (workRoot : System.FilePath) : IO Unit := do
  let dir := workRoot / "plugins-unit"
  let dist := dir / "dist"
  rmTree dir
  IO.FS.createDirAll (dir / "src")
  IO.FS.createDirAll dist

  -- Create a tiny Node JSON-RPC 2.0 external build plugin script
  let pluginScript := dir / "ext-plugin.mjs"
  IO.FS.writeFile pluginScript (
    "import { readFileSync } from 'node:fs';\n" ++
    "const raw = readFileSync(0, 'utf8');\n" ++
    "const req = JSON.parse(raw);\n" ++
    "const { id, method, params } = req;\n" ++
    "const input = params.input;\n" ++
    "let result = null;\n" ++
    "if (method === 'transform' && input.id.endsWith('.lp')) {\n" ++
    "  result = { code: input.code.replaceAll('__EXT_TOKEN__', 'EXT_REPLACED') };\n" ++
    "} else if (method === 'cssTransform') {\n" ++
    "  result = { code: input.code + '\\n/* ext-css-plugin */\\n' };\n" ++
    "} else if (method === 'generateBundle') {\n" ++
    "  result = { emitFiles: [{ fileName: 'ext-receipt.txt', content: 'from-external-rpc:' + input.bundle.target }], metadata: { extPlugin: true } };\n" ++
    "}\n" ++
    "process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id, result }) + '\\n');\n"
  )

  IO.FS.writeFile (dir / "lakefile.toml") "name = \"plugdemo\"\n\n[lakeport]\nentry = \"App\"\n"
  IO.FS.writeFile (dir / "lakeport.json") (
    "{\n" ++
    "  \"define\": { \"__BUILD_TAG__\": \"42\" },\n" ++
    "  \"plugins\": [\n" ++
    "    {\n" ++
    "      \"name\": \"test-node-rpc\",\n" ++
    "      \"command\": [\"node\", \"ext-plugin.mjs\"],\n" ++
    "      \"enforce\": \"post\",\n" ++
    "      \"hooks\": [\"transform\", \"cssTransform\", \"generateBundle\"]\n" ++
    "    }\n" ++
    "  ]\n" ++
    "}\n"
  )
  IO.FS.writeFile (dir / "src/tokens.css") ".tok { color: #123456; }\n"
  IO.FS.writeFile (dir / "src/main.css") "@import \"./tokens.css\";\n.card { padding: 8px; }\n"
  -- Cyclic CSS fixture
  IO.FS.writeFile (dir / "src/cyc_a.css") "@import \"./cyc_b.css\";\n"
  IO.FS.writeFile (dir / "src/cyc_b.css") "@import \"./cyc_a.css\";\n"

  let pkg ← match ← Project.loadPackage dir with
    | .ok p => pure p
    | .error e => throw <| IO.userError e.toString
  let cfg ← match ← Config.loadResolvedConfig pkg "build" "web" false with
    | .ok c => pure c
    | .error e => throw <| IO.userError e.toString

  let orderLogRef ← IO.mkRef (#[] : Array String)
  let prePlug : PluginHooks.BuildPlugin := {
    name := "custom:pre"
    enforce := .pre
    apply := .both
    configResolved := some fun _ => orderLogRef.modify (·.push "pre")
    resolveId := some fun _ inp => do
      if inp.source == "virtual:meta" then
        return .ok (some { id := "\x00virtual:meta", virtual := true })
      return .ok none
    load := some fun _ idStr => do
      if idStr == "\x00virtual:meta" then
        return .ok (some { code := "export const v = 1;" })
      return .ok none
  }
  let serveOnlyPlug : PluginHooks.BuildPlugin := {
    name := "custom:serve-only"
    enforce := .normal
    apply := .serve
    configResolved := some fun _ => orderLogRef.modify (·.push "serve-only")
  }
  let postPlug : PluginHooks.BuildPlugin := {
    name := "custom:post"
    enforce := .post
    apply := .build
    configResolved := some fun _ => orderLogRef.modify (·.push "post")
    optimizeBundle := some fun _ b =>
      pure (.ok (b.setMeta "optimizerHookRan" (.bool true)))
  }

  let pipe ← match ← Pipeline.PipelineInstance.create cfg #[postPlug, serveOnlyPlug, prePlug] with
    | .ok p => pure p
    | .error e => throw <| IO.userError s!"PipelineInstance.create failed: {e}"

  let orderLog ← orderLogRef.get
  assertEq orderLog #["pre", "post"] "pre runs before post and serve-only plugin skipped during build"

  -- Virtual module resolveId + load
  let resolved ← match ← pipe.runResolveId { source := "virtual:meta" } with
    | .ok r => pure r
    | .error e => throw <| IO.userError e.toString
  assertEq (resolved.map (·.id)) (some "\x00virtual:meta") "virtual module resolveId"
  let loaded ← match ← pipe.runLoad "\x00virtual:meta" with
    | .ok r => pure r
    | .error e => throw <| IO.userError e.toString
  assertEq (loaded.map (·.code)) (some "export const v = 1;") "virtual module load"

  -- Transform chain: built-in define + external JSON-RPC plugin
  let tr ← match ← pipe.runTransform "val = __BUILD_TAG__ + __EXT_TOKEN__" "src/App.lp" with
    | .ok r => pure r
    | .error e => throw <| IO.userError s!"runTransform failed: {e}"
  assertEq tr.code "val = 42 + EXT_REPLACED" "define + external JSON-RPC transform"

  -- cssTransform: @import bundling + external CSS plugin
  let mainCss ← IO.FS.readFile (dir / "src/main.css")
  let ctr ← match ← pipe.runCssTransform {
    code := mainCss, id := "src/main.css", kind := "global", sourcePath := some (dir / "src/main.css"), buildDir := dir
  } with
    | .ok r => pure r
    | .error e => throw <| IO.userError s!"runCssTransform failed: {e}"
  assertCond (containsSub ctr.code ".tok { color: #123456; }") "inlined @import ./tokens.css"
  assertCond (containsSub ctr.code "/* ext-css-plugin */") "external JSON-RPC cssTransform ran"

  -- Cyclic @import must fail cleanly
  let cycCss ← IO.FS.readFile (dir / "src/cyc_a.css")
  match ← pipe.runCssTransform {
    code := cycCss, id := "src/cyc_a.css", kind := "global", sourcePath := some (dir / "src/cyc_a.css"), buildDir := dir
  } with
  | .ok _ => throw <| IO.userError "cyclic @import unexpectedly succeeded"
  | .error e => assertCond (containsSub e.toString "cyclic CSS @import") s!"expected cyclic CSS @import error, got: {e}"

  -- optimizeBundle -> generateBundle -> writeBundle
  let b0 : PluginHooks.BundleState := { target := "web", distDir := dist }
  let b1 ← match ← pipe.runOptimizeBundle b0 with | .ok b => pure b | .error e => throw <| IO.userError e.toString
  let b2 ← match ← pipe.runGenerateBundle b1 with | .ok b => pure b | .error e => throw <| IO.userError e.toString
  match ← pipe.runWriteBundle b2 with | .ok () => pure () | .error e => throw <| IO.userError e.toString
  assertCond (← (dist / "ext-receipt.txt").pathExists) "external plugin emitted dist/ext-receipt.txt"
  assertEq (← IO.FS.readFile (dist / "ext-receipt.txt")) "from-external-rpc:web" "external plugin receipt contents"
  assertCond (b2.metadata.any fun (k, v) => k == "optimizerHookRan" && v == .bool true) "optimizeBundle hook metadata preserved"

  -- Path traversal guard in writeBundle
  let badBundle := b2.emitFile "../escape.txt" "nope"
  match ← pipe.runWriteBundle badBundle with
  | .ok () => throw <| IO.userError "writeBundle allowed path traversal"
  | .error (.buildFailed ds _) =>
    assertCond (ds.any fun d => containsSub d.message "escapes distDir") s!"expected escape diagnostic, got: {ds.map (·.message)}"
  | .error e => assertCond (containsSub e.toString "escapes distDir") s!"expected escape error, got: {e}"

  -- handleHotUpdate routing
  let hmrCss ← match ← pipe.runHandleHotUpdate {
    changedFiles := #[dir / "src/app.css"], target := "web", distDir := dist, config := pipe.config
  } with | .ok a => pure a | .error e => throw <| IO.userError e.toString
  match hmrCss with
  | .cssOnly _ _ => pure ()
  | _ => throw <| IO.userError "expected .cssOnly action for CSS-only edit"
  let hmrLp ← match ← pipe.runHandleHotUpdate {
    changedFiles := #[dir / "src/App.lp"], target := "web", distDir := dist, config := pipe.config
  } with | .ok a => pure a | .error e => throw <| IO.userError e.toString
  match hmrLp with
  | .fullRebuild _ _ => pure ()
  | _ => throw <| IO.userError "expected .fullRebuild action for .lp edit"

private def testTailwindScannerAndProxyUnit (workRoot : System.FilePath) : IO Unit := do
  -- Scanner extraction from `.lp` and `.lean`
  let sampleLp :=
    "import LakeportStyle\n" ++
    "def view (active : Bool) : Html Unit :=\n" ++
    "  <div class=\"flex items-center gap-4 p-6 bg-sky-500 dark:bg-stone-900 rounded-xl w-[180px]\">\n" ++
    "    <span className=\"text-white font-semibold data-[active=true]:text-teal-300 ring-sky-500/20\">Hello World</span>\n" ++
    "    <a href=\"https://example.com/path\" class={if active then \"hover:scale-105 @md:grid-cols-2\" else \"opacity-50\"}>Go</a>\n" ++
    "  </div>\n"
  let classes := Tailwind.extractClassesFromSource sampleLp
  for expected in #["flex", "items-center", "gap-4", "p-6", "bg-sky-500", "dark:bg-stone-900",
                    "rounded-xl", "w-[180px]", "text-white", "font-semibold",
                    "data-[active=true]:text-teal-300", "ring-sky-500/20",
                    "hover:scale-105", "@md:grid-cols-2", "opacity-50"] do
    assertCond (classes.contains expected) s!"Tailwind scanner missed class '{expected}'"
  assertCond (!classes.contains "https://example.com/path") "Tailwind scanner must ignore URLs"

  -- @source directives
  let cssWithSource := "@import \"tailwindcss\";\n@source \"../shared/ui\";\n@source '../extra';\n"
  assertEq (Tailwind.extractSourceDirectives cssWithSource) #["../shared/ui", "../extra"] "@source directives"
  assertCond (Tailwind.cssUsesTailwind cssWithSource) "cssUsesTailwind detects @import \"tailwindcss\""

  -- Existing precompiled `examples/tailwind-parity` must NOT auto-trigger Tailwind CLI
  let parityDir := Toolchain.repoDir / "examples/tailwind-parity"
  if ← (parityDir / "lakefile.toml").pathExists then
    let pkg ← match ← Project.loadPackage parityDir with
      | .ok p => pure p
      | .error e => throw <| IO.userError e.toString
    let cfg ← match ← Config.loadResolvedConfig pkg "build" "web" false with
      | .ok c => pure c
      | .error e => throw <| IO.userError e.toString
    let det ← Tailwind.detectTailwind cfg pkg.lakeport.css
    assertEq det.enabled false "examples/tailwind-parity with precompiled src/app.css stays backwards-compatible"

  -- Proxy rule matching & target rewriting
  let rule : Config.ProxyRule := { pathPrefix := "/api", target := "http://localhost:9001/backend", rewritePrefix := some "/v2" }
  assertCond (Pipeline.proxyRuleMatches rule "/api") "proxy exact match"
  assertCond (Pipeline.proxyRuleMatches rule "/api/items") "proxy segment match"
  assertCond (!Pipeline.proxyRuleMatches rule "/apiv2/items") "proxy rejects partial segment prefix"
  assertEq (Pipeline.parseHttpOrigin rule.target) (some ("127.0.0.1", 9001, "/backend")) "parseHttpOrigin"
  assertEq (Pipeline.computeProxyTarget rule "/api/items?page=2" "/backend") "/backend/v2/items?page=2" "computeProxyTarget"
  let _ := workRoot

def testPipelineUnit (workRoot : System.FilePath) : IO Unit := do
  testEnvAndConfigIsolation workRoot
  testAssetsFontsAndQueries workRoot
  testPluginOrderingHooksAndExternalRpc workRoot
  testTailwindScannerAndProxyUnit workRoot

/-! ## 2. End-to-End Turnkey Tailwind CSS v4 + Multi-Target + Live Dev HMR & Proxy Test -/

private def createTailwindFixtureApp (root : System.FilePath) (proxyPort : Nat) : IO Unit := do
  rmTree root
  IO.FS.createDirAll (root / "src")
  IO.FS.createDirAll (root / "assets/fonts")
  IO.FS.createDirAll (root / "public")

  IO.FS.writeFile (root / "lakefile.toml") (
    "name = \"tw4demo\"\n" ++
    "version = \"0.1.0\"\n\n" ++
    "[[lean_lib]]\n" ++
    "name = \"Tw4Demo\"\n" ++
    "srcDir = \"src\"\n" ++
    "roots = [\"App\"]\n\n" ++
    "[lakeport]\n" ++
    "entry = \"App\"\n" ++
    "app = \"App.app\"\n" ++
    "css = \"src/app.css\"\n" ++
    "outDir = \"dist\"\n" ++
    "bundleId = \"dev.lakeport.tw4demo\"\n\n" ++
    "[lakeport.web]\n" ++
    "title = \"TW4 Demo\"\n"
  )
  IO.FS.writeFile (root / "lakeport.json") (
    "{\n" ++
    "  \"define\": { \"__APP_BANNER__\": \"LakeportTW4Banner\" },\n" ++
    "  \"assets\": { \"hash\": true, \"publicDir\": \"public\", \"assetsDir\": \"assets\" },\n" ++
    "  \"dev\": {\n" ++
    "    \"hmrCssOnly\": true,\n" ++
    "    \"proxy\": {\n" ++
    s!"      \"/api\": \{ \"target\": \"http://127.0.0.1:{proxyPort}\", \"rewritePrefix\": \"/upstream\" }\n" ++
    "    }\n" ++
    "  }\n" ++
    "}\n"
  )
  IO.FS.writeFile (root / ".env")
    "LAKEPORT_PUBLIC_APP_LABEL=LakeportTW4\nAPI_SECRET=TOP_SECRET_NEVER_LEAK\n"
  IO.FS.writeFile (root / "assets/icon.svg")
    "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 16 16\"><rect width=\"16\" height=\"16\" fill=\"#0ea5e9\"/></svg>\n"
  IO.FS.writeBinFile (root / "assets/fonts/DemoSans-Regular.woff2") "wOF2-demo-font".toUTF8
  IO.FS.writeFile (root / "public/health.txt") "public-ok-v4\n"

  IO.FS.writeFile (root / "src/app.css") (
    "@import \"tailwindcss\";\n\n" ++
    "@theme {\n" ++
    "  --color-brand: #0ea5e9;\n" ++
    "}\n\n" ++
    ".hero-badge {\n" ++
    "  background-image: url(\"/assets/icon.svg\");\n" ++
    "  border-color: var(--color-brand);\n" ++
    "}\n"
  )
  IO.FS.writeFile (root / "src/App.lp") (
    "import LakeportStyle\n" ++
    "namespace App\n" ++
    "open LakeportStyle Lakeport.Signals\n\n" ++
    "def view (active : Bool) : StyledView Unit Unit :=\n" ++
    "  <main class=\"min-h-screen flex flex-col items-center justify-center p-6 bg-sky-500 text-white\" data-active={if active then \"true\" else \"false\"}>\n" ++
    "    <section class=\"hero-badge rounded-xl shadow-lg p-4 gap-2\">\n" ++
    "      <h1 class=\"text-2xl font-bold\">__APP_BANNER__</h1>\n" ++
    "      <p class=\"text-sm opacity-90\">Turnkey Tailwind v4</p>\n" ++
    "      <button class=\"px-4 py-2 rounded-lg bg-slate-900\" onClick={()}>Bump</button>\n" ++
    "    </section>\n" ++
    "  </main>\n\n" ++
    "def app : StyledApp Bool Unit Unit Unit Term where\n" ++
    "  initial := fun _ => false\n" ++
    "  view := view\n" ++
    "  handleEvent := fun s _ _ => some (!s, [])\n" ++
    "  edit := fun _ _ _ => none\n" ++
    "  message := fun s _ => (s, [])\n" ++
    "  decodeNamed := fun _ _ => .error (.codec .badTag)\n" ++
    "  commandImage := fun _ => Named.natCommandImage\n" ++
    "  appCommit := fun s => if s then 1 else 0\n" ++
    "  descriptor := \"tw4demo/1\"\n" ++
    "end App\n"
  )

def testTailwindAndDevPipelineE2E (workRoot : System.FilePath) : IO Unit := do
  -- Ensure Tailwind v4.3.5 CLI is available on this host
  let twBin ← match ← Tailwind.resolveTailwindBinary workRoot {} with
    | .ok b => pure b
    | .error e => throw <| IO.userError s!"Tailwind CSS v4.3.5 binary required for E2E test: {e}"
  assertCond (containsSub twBin.version "4.") s!"expected Tailwind v4, got {twBin.version}"

  let appDir := workRoot / "tw4-e2e-app"
  -- Reserve an ephemeral port for the mock proxy upstream by starting a small Node server
  let upstreamScript := workRoot / "mock-upstream.mjs"
  let upstreamPortFile := workRoot / "upstream.port"
  let upstreamStopFile := workRoot / "upstream.stop"
  IO.FS.writeFile upstreamScript (
    "import http from 'node:http';\n" ++
    "import { writeFileSync, existsSync } from 'node:fs';\n" ++
    "const [portFile, stopFile] = process.argv.slice(2);\n" ++
    "const srv = http.createServer((req, res) => {\n" ++
    "  res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });\n" ++
    "  res.end(JSON.stringify({ ok: true, method: req.method, url: req.url }));\n" ++
    "});\n" ++
    "srv.listen(0, '127.0.0.1', () => {\n" ++
    "  writeFileSync(portFile, String(srv.address().port) + '\\n');\n" ++
    "});\n" ++
    "const iv = setInterval(() => { if (existsSync(stopFile)) { clearInterval(iv); srv.close(() => process.exit(0)); } }, 50);\n"
  )
  let upChild ← IO.Process.spawn {
    cmd := "node"
    args := #[upstreamScript.toString, upstreamPortFile.toString, upstreamStopFile.toString]
    stdout := .piped
    stderr := .piped
  }
  try
    -- Wait for mock upstream port
    let mut upPort : Nat := 0
    for _ in [0:100] do
      if ← upstreamPortFile.pathExists then
        let txt := strTrim (← IO.FS.readFile upstreamPortFile)
        if let some n := txt.toNat? then
          upPort := n
          break
      IO.sleep 30
    assertCond (upPort > 0) "mock upstream HTTP server failed to bind"

    createTailwindFixtureApp appDir upPort

    -- 1. Full Web build with ZERO manual Tailwind invocation
    let webRes ← match ← Build.buildWeb appDir none true false (some "spa") with
      | .ok r => pure r
      | .error (.buildFailed ds phase) =>
        let msgs := "\n".intercalate (ds.toList.map (·.format))
        throw <| IO.userError s!"turnkey Tailwind v4 buildWeb failed in {phase}:\n{msgs}"
      | .error e => throw <| IO.userError s!"turnkey Tailwind v4 buildWeb failed: {e}"
    assertEq webRes.tailwindActive true "buildWeb detected and compiled Tailwind CSS v4"
    assertCond (webRes.wasmBytes > 0) "buildWeb produced real Wasm binary"
    assertCond (!webRes.phaseTimings.isEmpty) "buildWeb recorded phase timings"

    let distWeb := webRes.distDir
    let bundleCss ← IO.FS.readFile (distWeb / "bundle.css")
    assertCond (containsSub bundleCss ".bg-sky-500") "compiled Tailwind .bg-sky-500 in bundle.css"
    assertCond (containsSub bundleCss ".rounded-xl") "compiled Tailwind .rounded-xl in bundle.css"
    assertCond (containsSub bundleCss "--color-brand") "Tailwind @theme token preserved in bundle.css"
    assertCond (containsSub bundleCss "font-family: \"DemoSans\"") "custom font @font-face generated in bundle.css"
    assertCond (containsSub bundleCss "/assets/icon-" && !containsSub bundleCss "url(\"/assets/icon.svg\")") "CSS url() rewritten to hashed asset"
    assertCond (← (distWeb / "health.txt").pathExists) "public/health.txt staged verbatim"
    assertEq (← IO.FS.readFile (distWeb / "health.txt")) "public-ok-v4\n" "public/health.txt content"

    -- Verify strict env isolation in dist/web/index.html & build-manifest.json
    let indexHtml ← IO.FS.readFile (distWeb / "index.html")
    assertCond (containsSub indexHtml "LAKEPORT_PUBLIC_APP_LABEL") "index.html injects LAKEPORT_PUBLIC_*"
    assertCond (containsSub indexHtml "LakeportTW4") "index.html contains public env value"
    assertCond (!containsSub indexHtml "TOP_SECRET_NEVER_LEAK" && !containsSub indexHtml "API_SECRET") "index.html NEVER leaks private env"
    let manifestRaw ← IO.FS.readFile (appDir / ".lakeport/build/web/build-manifest.json")
    assertCond (!containsSub manifestRaw "TOP_SECRET_NEVER_LEAK") "build-manifest.json NEVER leaks private env"

    -- Verify .lpcss binary has compiled Tailwind utility rules (cross-target native parity!)
    let lpcssDec ← match ← LpCss.read (distWeb / "bundle.lpcss") with
      | .ok d => pure d
      | .error e => throw <| IO.userError s!"LpCss.read failed: {e}"
    assertCond (lpcssDec.strings.contains "bg-sky-500") "bundle.lpcss contains compiled Tailwind class bg-sky-500"
    assertCond (lpcssDec.strings.contains "rounded-xl") "bundle.lpcss contains compiled Tailwind class rounded-xl"
    assertCond (lpcssDec.rules.size > 5) s!"expected >5 native lpcss rules from Tailwind v4, got {lpcssDec.rules.size}"

    -- 2. Verify native targets (`linux`, `android`, `ios`, `macos`, `windows`) all receive turnkey Tailwind v4 `bundle.lpcss`, fonts, assets & public-only env
    for natTarget in #["linux", "android", "ios", "macos", "windows"] do
      let natRes ← match ← Build.prepareNative appDir natTarget true with
        | .ok r => pure r
        | .error e => throw <| IO.userError s!"prepareNative ({natTarget}) failed: {e}"
      assertEq natRes.tailwindActive true s!"prepareNative ({natTarget}) tailwindActive"
      let natLpcss ← match ← LpCss.read (natRes.distDir / "bundle.lpcss") with
        | .ok d => pure d
        | .error e => throw <| IO.userError s!"LpCss.read ({natTarget}) failed: {e}"
      assertCond (natLpcss.strings.contains "bg-sky-500") s!"{natTarget} bundle.lpcss contains bg-sky-500"
      let natManText ← IO.FS.readFile (natRes.distDir / "manifest.json")
      let natManJson ← match Lean.Json.parse natManText with
        | .ok j => pure j
        | .error e => throw <| IO.userError s!"{natTarget} manifest.json invalid JSON: {e}"
      let stylesJson := (natManJson.getObjVal? "styles").toOption.getD .null
      assertEq (stylesJson.getObjValAs? Bool "tailwind_active").toOption (some true) s!"{natTarget} manifest records tailwind_active"
      assertCond (containsSub natManText "DemoSans") s!"{natTarget} manifest registers custom font"
      assertCond (containsSub natManText "LAKEPORT_PUBLIC_APP_LABEL") s!"{natTarget} manifest includes public env"
      assertCond (!containsSub natManText "TOP_SECRET_NEVER_LEAK") s!"{natTarget} manifest NEVER leaks private env"

    -- 3. Live `lakeport dev` test: verify dev.proxy forwarding + millisecond CSS-only Tailwind hot-swap over SSE
    let devPortFile := workRoot / "dev.port"
    let devStopFile := workRoot / "dev.stop"
    let lakeportBin ← IO.appPath
    let devChild ← IO.Process.spawn {
      cmd := lakeportBin.toString
      args := #["dev", appDir.toString, "--host", "127.0.0.1", "--port", "0",
                "--ready-port-file", devPortFile.toString,
                "--stop-flag-file", devStopFile.toString, "--no-mcp"]
      stdout := .piped
      stderr := .piped
    }
    try
      let mut devPort : Nat := 0
      for _ in [0:400] do
        if ← devPortFile.pathExists then
          let txt := strTrim (← IO.FS.readFile devPortFile)
          if let some n := txt.toNat? then
            devPort := n
            break
        IO.sleep 100
      assertCond (devPort > 0) "lakeport dev failed to write ready port file"

      -- Test static + public + dev.proxy via Node client and also subscribe to /__lakeport_hmr SSE while editing app.css
      let hmrProbeScript := workRoot / "hmr-probe.mjs"
      IO.FS.writeFile hmrProbeScript (
        "import http from 'node:http';\n" ++
        "import { readFileSync, writeFileSync } from 'node:fs';\n" ++
        "const [portStr, cssPath] = process.argv.slice(2);\n" ++
        "const port = Number(portStr);\n" ++
        "async function getText(path) {\n" ++
        "  const r = await fetch(`http://127.0.0.1:${port}${path}`);\n" ++
        "  return { status: r.status, body: await r.text() };\n" ++
        "}\n" ++
        "const health = await getText('/health.txt');\n" ++
        "if (health.status !== 200 || health.body.trim() !== 'public-ok-v4') throw new Error('public/health.txt failed: ' + JSON.stringify(health));\n" ++
        "const proxied = await getText('/api/ping?hello=tw4');\n" ++
        "if (proxied.status !== 200) throw new Error('proxy failed: ' + JSON.stringify(proxied));\n" ++
        "const pj = JSON.parse(proxied.body);\n" ++
        "if (!pj.ok || pj.url !== '/upstream/ping?hello=tw4') throw new Error('unexpected proxy response: ' + proxied.body);\n" ++
        "// Connect to SSE /__lakeport_hmr, mutate src/app.css, and expect a fast CSS-only event\n" ++
        "const sseEv = await new Promise((resolve, reject) => {\n" ++
        "  const timer = setTimeout(() => reject(new Error('timed out waiting for CSS HMR SSE event')), 15000);\n" ++
        "  const req = http.get(`http://127.0.0.1:${port}/__lakeport_hmr`, (res) => {\n" ++
        "    let buf = '';\n" ++
        "    let edited = false;\n" ++
        "    res.on('data', (chunk) => {\n" ++
        "      buf += chunk.toString('utf8');\n" ++
        "      if (!edited && buf.includes(': connected')) {\n" ++
        "        edited = true;\n" ++
        "        const orig = readFileSync(cssPath, 'utf8');\n" ++
        "        writeFileSync(cssPath, orig + '\\n.hot-reloaded-marker { color: #22c55e; }\\n');\n" ++
        "      }\n" ++
        "      for (const line of buf.split('\\n')) {\n" ++
        "        if (line.startsWith('data: ')) {\n" ++
        "          const ev = JSON.parse(line.slice(6));\n" ++
        "          if (ev.type === 'css') {\n" ++
        "            clearTimeout(timer);\n" ++
        "            req.destroy();\n" ++
        "            resolve(ev);\n" ++
        "          }\n" ++
        "        }\n" ++
        "      }\n" ++
        "    });\n" ++
        "  });\n" ++
        "  req.on('error', () => {});\n" ++
        "});\n" ++
        "if (!sseEv.sha256 || sseEv.tailwind !== true) throw new Error('unexpected CSS SSE event: ' + JSON.stringify(sseEv));\n" ++
        "const updatedCss = await getText('/bundle.css');\n" ++
        "if (!updatedCss.body.includes('.hot-reloaded-marker')) throw new Error('updated bundle.css missing hot-reloaded-marker');\n" ++
        "console.log(JSON.stringify({ ok: true, proxy: pj, sseEv }));\n"
      )
      let probeRes ← IO.Process.output {
        cmd := "node"
        args := #[hmrProbeScript.toString, toString devPort, (appDir / "src/app.css").toString]
      }
      assertCond (probeRes.exitCode == 0) s!"live dev proxy/HMR probe failed:\nstdout: {probeRes.stdout}\nstderr: {probeRes.stderr}"
    finally
      IO.FS.writeFile devStopFile "stop\n"
      let _ ← devChild.wait
  finally
    IO.FS.writeFile upstreamStopFile "stop\n"
    let _ ← upChild.wait

/-- Unit tests for `LakeportCli.Progress`: NDJSON schema `lakeport.progress/1`,
    balanced `phase_start`/`phase_end` (including failure auto-close), concurrent
    heartbeats during a slow subprocess, and human output formatting. -/
def testProgressUnit : IO Unit := do
  -- 1. Pure parser & timestamp helpers
  assertEq (Progress.parseProgressMode? "text") (some .text) "parse text"
  assertEq (Progress.parseProgressMode? "JSON") (some .json) "parse JSON"
  assertEq (Progress.parseProgressMode? "") (some .text) "parse empty -> text"
  assertEq (Progress.parseProgressMode? "xml") none "reject unknown mode"
  assertEq (Progress.daysFromCivil 1970 1 1) 0 "epoch day 0"
  assertEq (Progress.daysFromCivil 2026 11 29) 20786 "2026-11-29 days"
  assertEq (Progress.parseUtcIso8601Ms "2026-11-29T00:00:01.250999+00:00")
    (20786 * 86400000 + 1250) "parseUtcIso8601Ms exact"
  assertEq (Progress.formatPhaseStartLine "wasm:link" "release")
    "▶ wasm:link (release) …" "phase start line"
  assertEq (Progress.formatHeartbeatLine "wasm:link" 40200 "em++")
    "… wasm:link 40s (em++ running)" "heartbeat line"

  -- 2. Success flow with real slow subprocess (`sleep 0.45`) and 100ms heartbeat interval
  let jsonRef ← IO.mkRef (#[] : Array String)
  let textRef ← IO.mkRef (#[] : Array String)
  Progress.withSession "build" "web" .json false (some 100) (some jsonRef) (some textRef) do
    Progress.phaseStart "config"
    Progress.phaseEnd "config" true 3 "6 plugins"
    Progress.phaseStart "wasm:link" "release"
    let out ← Progress.runProcessWithHeartbeat "wasm:link" "sleep" "" {
      cmd := "/bin/sleep"
      args := #["0.45"]
    }
    assertEq out.exitCode 0 "sleep exited 0"
    Progress.phaseEnd "wasm:link" true 450 "ok"
    Progress.emitDone true (some "/tmp/dist/web") (some "/tmp/build-manifest.json")

  let jsonLines ← jsonRef.get
  let textLines ← textRef.get
  assertCond (textLines.any (· == "▶ config …")) "stdout has config start"
  assertCond (textLines.any (· == "▶ wasm:link (release) …")) "stdout has wasm:link start"
  let hbTextLines := textLines.filter (fun l => l.startsWith "… wasm:link " && containsSub l "(sleep running)")
  assertCond (hbTextLines.size >= 2) s!"expected >=2 human heartbeat lines, got {hbTextLines.size}: {textLines}"

  let mut starts : Array String := #[]
  let mut ends : Array String := #[]
  let mut hbCount : Nat := 0
  let mut subStartCount : Nat := 0
  let mut subEndCount : Nat := 0
  let mut doneCount : Nat := 0
  let mut prevElapsed : Nat := 0
  let mut prevTs : Nat := 0
  for line in jsonLines do
    let j ← match Lean.Json.parse line with
      | .ok v => pure v
      | .error e => throw <| IO.userError s!"invalid NDJSON line: {e}: {line}"
    assertEq (j.getObjValAs? Nat "v").toOption (some 1) "v=1"
    assertEq (j.getObjValAs? String "schema").toOption (some Progress.schemaId) "schema id"
    let ev := (j.getObjValAs? String "event").toOption.getD ""
    let ph := (j.getObjValAs? String "phase").toOption.getD ""
    let el := (j.getObjValAs? Nat "elapsed_ms").toOption.getD 0
    let ts := (j.getObjValAs? Nat "ts_ms").toOption.getD 0
    assertCond (el >= prevElapsed) "elapsed_ms monotonic"
    assertCond (ts >= prevTs) "ts_ms monotonic"
    prevElapsed := el
    prevTs := ts
    if ev == "phase_start" then starts := starts.push ph
    else if ev == "phase_end" then
      ends := ends.push ph
      assertEq (j.getObjValAs? Bool "ok").toOption (some true) s!"phase_end ok for {ph}"
      assertCond (j.getObjValAs? Nat "ms").toOption.isSome s!"phase_end ms for {ph}"
    else if ev == "heartbeat" then
      hbCount := hbCount + 1
      assertEq (j.getObjValAs? String "subprocess").toOption (some "sleep") "heartbeat subprocess"
      assertEq (j.getObjValAs? String "status").toOption (some "running") "heartbeat status"
    else if ev == "subprocess_start" then subStartCount := subStartCount + 1
    else if ev == "subprocess_end" then
      subEndCount := subEndCount + 1
      assertEq (j.getObjValAs? Bool "ok").toOption (some true) "subprocess_end ok"
      assertEq (j.getObjValAs? Nat "exit_code").toOption (some 0) "subprocess_end exit_code"
    else if ev == "done" then
      doneCount := doneCount + 1
      assertEq (j.getObjValAs? Bool "ok").toOption (some true) "done ok"
      assertEq (j.getObjValAs? String "output_path").toOption (some "/tmp/dist/web") "done output_path"
      assertEq (j.getObjValAs? String "report_path").toOption (some "/tmp/build-manifest.json") "done report_path"
  assertEq starts ends "balanced phase_start/phase_end"
  assertCond (hbCount >= 2) s!"expected >=2 NDJSON heartbeats, got {hbCount}"
  assertEq subStartCount 1 "subprocess_start count"
  assertEq subEndCount 1 "subprocess_end count"
  assertEq doneCount 1 "done count"

  -- 3. Failure flow: unclosed phase auto-closes on emitDone, diagnostics emitted as NDJSON
  let failJsonRef ← IO.mkRef (#[] : Array String)
  let failTextRef ← IO.mkRef (#[] : Array String)
  Progress.withSession "check" "web" .json false (some 100) (some failJsonRef) (some failTextRef) do
    Progress.phaseStart "lean" "1 module(s)"
    Progress.emitDiagnostic "lean" { file := "src/App.lean", line := 10, col := 4, message := "type mismatch", code := "lean", severity := "error" }
    Progress.emitDone false none none (some "lean") (some "lean failed (1 error(s))")

  let failLines ← failJsonRef.get
  let mut fStarts : Nat := 0
  let mut fEndsFalse : Nat := 0
  let mut fDiags : Nat := 0
  let mut fDoneFalse : Nat := 0
  for line in failLines do
    let j ← match Lean.Json.parse line with
      | .ok v => pure v
      | .error e => throw <| IO.userError s!"invalid fail NDJSON: {e}: {line}"
    let ev := (j.getObjValAs? String "event").toOption.getD ""
    if ev == "phase_start" then fStarts := fStarts + 1
    else if ev == "phase_end" && (j.getObjValAs? Bool "ok").toOption == some false then fEndsFalse := fEndsFalse + 1
    else if ev == "diagnostic" then fDiags := fDiags + 1
    else if ev == "done" && (j.getObjValAs? Bool "ok").toOption == some false then fDoneFalse := fDoneFalse + 1
  assertEq fStarts 1 "fail phase_start count"
  assertEq fEndsFalse 1 "unclosed phase auto-closed with ok=false"
  assertEq fDiags 1 "diagnostic emitted"
  assertEq fDoneFalse 1 "done ok=false emitted"

end LakeportCli.TestPipeline
